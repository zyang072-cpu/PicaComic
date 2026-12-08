# Pica Comic 维护分支

维护版基于 wgh136/PicaComic 的 master（`155cf0c`），沿用仓库的 [MIT 许可证](LICENSE)。
维护者使用 OpenAI Codex 排查问题、修改代码、编写回归测试并构建安卓安装包。当前维护分支为 `codex/maintenance`，版本为 `4.0.8+408`。

## 4.0.8 的 Pixiv 账号与页面显示

在安卓的「我 → 账号管理 → Pixiv」进入 Pixiv 官方登录页。登录后，「收藏 → 网络 → Pixiv 收藏」可以分别查看公开与非公开收藏。「探索」增加 Pixiv 主页和按站点顺序显示的关注动态。搜索框也可以直接打开作品链接。Pixiv 请求日志记录操作、状态码和错误类型，以便区分网络、会话和解析问题。

停用漫画源后，探索、分类和网络收藏会刷新，并保留已有本地收藏。「关于」里的项目与反馈链接已指向本维护仓库。

## 4.0.7 的搜图与 Pixiv

安卓的搜图 Bot 和 SauceNAO 使用内置浏览器。搜索结果里的 Pixiv 作品链接打开应用详情页，作者页留在内置浏览器。Pixiv 默认启用，在应用搜索中可选择“插画和漫画”或“漫画”。当前通过访客接口搜索站点向访客开放的作品，阅读器支持单页插画和多页漫画。

## 4.0.6 的漫画源更新

- EH 的“通过 cookie 身份信息快速填写”支持多行字段和标准 Cookie 请求头。登录时先检查论坛账号，论坛不可用时通过收藏页面验证。
- JM 更新了四个 API 分流。在禁漫天堂设置的 Api Domain 一栏可以看到并切换实际域名。
- NH 的首页、搜索、详情和收藏使用 nhentai.net 的 v2 API。账号管理支持网页登录和个人 API Key，通过收藏接口验证后保存。网站要求浏览器验证时，首页提供系统浏览器入口。

## 4.0.5 的维护功能

- nhentai：兼容封面和缩略图的 src/data-src/data-cfsrc、纯文本标题以及新版 API v2 图片地址；保留旧网页内嵌 JSON 的读取方式。缺少正文数据时给出明确错误，不再对缺失网页节点直接取非空值。
- 搜图 bot：安卓默认交给系统浏览器打开；内置浏览器的“在浏览器中打开”和“复制链接”保留完整网址。
- 本地漫画：下载页右上角新增导入入口，支持 ZIP、CBZ 和图片文件夹。一本归档或文件夹作为一本漫画，子文件夹作为章节，图片和章节按数字自然排序。
- 导入的漫画可离线阅读、从历史页继续阅读、删除和导出。原始文件保持原样；导入过程失败会清理未完成的副本。当前不支持把导入漫画加入网络作品收藏夹。
- 安卓文件夹通过系统文档选择器读取，不依赖“所有文件访问”权限。

支持 JPG/JPEG、PNG、WebP、GIF、BMP、AVIF 图片。RAR/CBR、7Z/CB7 和 PDF 不在本次导入范围。
单个压缩包上限 2 GB、总解压内容上限 4 GB、单张图片上限 128 MB、条目上限 50000。
ZIP 支持普通存储和 Deflate；不支持加密归档。导入时校验实际输出大小和 CRC。

## 安装与旧数据

维护版包名为 com.github.wgh136.pica_comic.maintenance，名称为“Pica Comic 维护版”，可以与原版共存。
原作者的签名私钥不可得，维护版不能直接覆盖原版。

1. 在原版导出应用数据备份，保留原备份。
2. 安装维护版，在备份与恢复入口导入原版的 .picadata。
3. 收藏和阅读记录沿用原有数据结构。下载漫画文件不随应用数据备份自动搬运，可另外复制下载目录。

本地导入条目使用新的独立标识，不改写旧漫画或原有数据库表结构。
应用数据备份不是本地漫画图片的完整备份；漫画正文请使用下载页的导出功能或保留原文件。

## 构建

使用 Flutter 3.24.5 / Dart 3.5.4、JDK 17、Android SDK 34、
NDK 25.1.8937393 和 CMake 3.10.2 / 3.22.1。
依赖保留原锁文件的版本，新增 archive 和 path 的直接依赖声明。

    flutter pub get --enforce-lockfile
    flutter analyze --no-fatal-infos --no-fatal-warnings
    flutter test
    flutter build apk --release --target-platform android-arm64

安卓脚本支持 UTF-8 路径，并保留 namespace，独立设置维护版 applicationId。
Windows 上旧版 Flutter 的 AOT 与着色器编译工具仍需英文工作路径；请将源码与 SDK 放在英文路径下构建。
android/key.properties 存在时使用其指定的发布签名；不存在时使用调试签名，方便编译验证。
要持续覆盖升级，必须长期使用同一把发布密钥；密钥与 key.properties 均不应提交到 Git。

GitHub Actions 的 Android maintenance 工作流支持手动构建。
设置 MAINTENANCE_KEYSTORE_BASE64、MAINTENANCE_STORE_PASSWORD、
MAINTENANCE_KEY_PASSWORD、MAINTENANCE_KEY_ALIAS 四个仓库 Secrets 后，
工作流会使用对应的持久发布密钥；未配置时，产物仅作为调试签名测试包。工作流只上传实际包含 Flutter ARM64 引擎的 ARM64 APK。

Windows 运行数据库集成测试时，设置 SQLITE3_LIBRARY_PATH 指向与 Flutter 兼容的 sqlite3.dll。
Linux/macOS 使用系统 SQLite。未设置该变量的 Windows 会明确跳过这一个数据库集成用例。

## 验证范围

回归测试覆盖 nhentai 新旧格式、缺字段和验证页、ZIP/CBZ、目录导入、
章节及图片排序、CRC 损坏、越界路径、失败清理、同名导入、数据库重开、
离线页读取、历史位置写入和删除后源文件保留。

解析测试使用合成响应，不包含漫画正文。测试通过不能替代用户设备上对真实站点、
Cloudflare、搜图站点及安卓文档提供程序的验证。
原项目中未涉及本次修改的静态检查提示仍然保留。
