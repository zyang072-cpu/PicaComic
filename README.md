# Pica Comic 维护版

Pica Comic 是一款用 Flutter 开发的多漫画源阅读器，最初是哔咔的非官方客户端。原项目停止更新后，zyang072-cpu 在 `codex/maintenance` 分支继续维护安卓版本。维护者使用 OpenAI Codex 排查漫画源兼容问题、修改代码、编写回归测试和构建安装包。[原项目](https://github.com/wgh136/PicaComic) · [维护记录](MAINTENANCE.md)

## 维护版能做什么

- **搜索与阅读**　内置哔咔、E-Hentai / ExHentai、禁漫天堂（JMComic）、Hitomi、绅士漫画、nhentai 和 Pixiv。支持在线阅读、下载、阅读历史、本地收藏、部分漫画源的账号收藏，以及通过 WebDAV 同步数据。从 3.0.0 起也支持添加自定义漫画源。
- **Pixiv 与搜图**　在应用搜索中选择 Pixiv，可以查找访客可见的插画和漫画，用内置阅读器浏览单页或多页作品。在安卓的「我 → 账号管理」登录 Pixiv 后，可到「探索」查看关注作者的新作，到「收藏」查看公开与非公开收藏。在安卓的「工具」里使用搜图 Bot 或 SauceNAO，点结果中的 Pixiv 作品链接即可打开应用内详情，返回后可继续浏览搜图结果。
- **本地漫画**　在「下载」页右上角选择「导入本地漫画」，可以导入 ZIP、CBZ 或图片文件夹。子文件夹会作为章节，章节和图片按数字顺序排列，离线阅读也会记录进度。

## 从原版迁移

安卓维护版使用独立包名，可以和原版同时安装。要保留收藏和阅读记录，请先在原版导出 `.picadata` 备份，再到维护版的「备份与恢复」导入。已下载的漫画图片需要另行复制，建议确认收藏、阅读进度和下载内容都已迁移后再卸载原版。

## 从源码构建安卓版

本分支使用 Flutter 3.24.5、JDK 17 和 Android SDK 34。Windows 用户请把源码和 Flutter SDK 放在纯英文路径下。[Flutter 安装指南](https://docs.flutter.dev/get-started/install) · [完整构建与签名说明](MAINTENANCE.md#构建)

```sh
git clone --branch codex/maintenance https://github.com/zyang072-cpu/PicaComic.git
cd PicaComic
flutter pub get --enforce-lockfile
flutter build apk --release --target-platform android-arm64
```

## 致谢与许可

- 感谢 wgh136 和原项目贡献者开发 Pica Comic。[原项目仓库](https://github.com/wgh136/PicaComic)
- 禁漫天堂的图片重组算法来自 [JMComic-qt](https://github.com/tonquer/JMComic-qt)。
- 漫画标签的中文翻译来自 [EhTagTranslation 标签数据库](https://github.com/EhTagTranslation/Database)。

本仓库采用 [MIT 许可证](LICENSE)。
