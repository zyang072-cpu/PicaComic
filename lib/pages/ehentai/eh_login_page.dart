import '../../network/eh_network/eh_session.dart';

import 'package:flutter/material.dart';
import 'package:pica_comic/components/components.dart';
import 'package:pica_comic/pages/ehentai/eh_user_cookie_parser.dart';
import 'package:pica_comic/pages/webview.dart';
import 'package:pica_comic/tools/translations.dart';
import 'package:url_launcher/url_launcher_string.dart';

import '../../foundation/app.dart';
import '../../network/eh_network/eh_main_network.dart';

class EhLoginPage extends StatefulWidget {
  const EhLoginPage({Key? key}) : super(key: key);

  @override
  State<EhLoginPage> createState() => _EhLoginPageState();
}

class _EhLoginPageState extends State<EhLoginPage> {
  final c1 = TextEditingController();
  final c2 = TextEditingController();
  final c3 = TextEditingController();
  final c4 = TextEditingController();
  bool logging = false;
  late EhUserCookieParserController cookieParserController;

  @override
  void initState() {
    super.initState();
    cookieParserController = EhUserCookieParserController();
  }

  @override
  void dispose() {
    c1.dispose();
    c2.dispose();
    c3.dispose();
    c4.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text("登录".tl),
      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Center(
              child: SizedBox(
                width: 400,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      "Cookies",
                      style: TextStyle(fontSize: 18),
                    ).paddingLeft(6),
                    const SizedBox(
                      height: 8,
                    ),
                    Padding(
                      padding: const EdgeInsets.all(5),
                      child: TextField(
                        controller: c1,
                        decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                            labelText: "ipb_member_id"),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(5),
                      child: TextField(
                        controller: c2,
                        decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                            labelText: "ipb_pass_hash"),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(5),
                      child: TextField(
                        controller: c3,
                        decoration: InputDecoration(
                            border: const OutlineInputBorder(),
                            labelText: "igneous(非必要)".tl),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(5),
                      child: TextField(
                        controller: c4,
                        decoration: InputDecoration(
                            border: const OutlineInputBorder(),
                            labelText: "star(非必要)".tl),
                      ),
                    ),
                    EhUserCookieParser(
                      controller: cookieParserController,
                    ),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 500),
                      switchInCurve: Curves.easeInOut,
                      switchOutCurve: Curves.easeInOut,
                      child: cookieParserController.visible
                          ? _buildCookieParserButtonGroup(
                              cookieParserController)
                          : TextButton(
                              onPressed: () {
                                if (cookieParserController.visible) return;
                                cookieParserController.show();
                                setState(() {});
                              },
                              child: Text('通过 cookie 身份信息快速填写'.tl),
                            ),
                    ),
                    const SizedBox(
                      height: 8,
                    ),
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(0, 8, 0, 0),
                        child: !logging
                            ? FilledButton(
                                child: Text("登录".tl),
                                onPressed: () {
                                  if (c1.text == "" || c2.text == "") {
                                    showToast(message: "请填写完整".tl);
                                  } else {
                                    login(c1.text, c2.text, c3.text, c4.text);
                                  }
                                },
                              )
                            : const CircularProgressIndicator(),
                      ),
                    ),
                    const SizedBox(
                      height: 10,
                    ),
                    Center(
                      child: SizedBox(
                        height: 40,
                        child: TextButton(
                          onPressed: loginWithWebview,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text("在Webview中登录".tl),
                              const Icon(
                                Icons.arrow_outward,
                                size: 15,
                              )
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(
                      height: 5,
                    ),
                    Center(
                      child: SizedBox(
                        height: 40,
                        child: TextButton(
                          onPressed: () => launchUrlString(
                              "https://forums.e-hentai.org/index.php?act=Reg&CODE=00",
                              mode: LaunchMode.externalApplication),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text("注册".tl),
                              const Icon(
                                Icons.arrow_outward,
                                size: 15,
                              )
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          ],
        ),
      ),
    );
  }

  Row _buildCookieParserButtonGroup(
      EhUserCookieParserController cookieParserController) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Button.text(
          onPressed: () {
            cookieParserController.hide();
            setState(() {});
          },
          child: Text('隐藏'.tl),
        ),
        const SizedBox(width: 16),
        Button.outlined(
          onPressed: () {
            final cookieMap = cookieParserController.parse();
            if (cookieMap.isEmpty) return;
            setState(() {
              c1.text = cookieMap['ipb_member_id'] ?? '';
              c2.text = cookieMap['ipb_pass_hash'] ?? '';
              c3.text = cookieMap['igneous'] ?? '';
              c4.text = cookieMap['star'] ?? '';
            });
          },
          child: Text('解析'.tl),
        ),
        const SizedBox(width: 4),
      ],
    );
  }

  void loginWithWebview() async {
    if (logging) return;
    const forum = 'https://forums.e-hentai.org/';
    const loginUrl = '${forum}index.php?act=Login&CODE=00';
    if (App.isMobile) {
      final session = await context.to<Map<String, String>>(() => Builder(
            builder: (pageContext) => AppWebview(
              singlePage: true,
              initialUrl: loginUrl,
              onPageLoaded: (url, controller) async {
                if (Uri.tryParse(url)?.host != 'forums.e-hentai.org') return;
                final forumCookies = await controller.getCookies(forum) ?? {};
                if (forumCookies['ipb_member_id']?.isNotEmpty != true ||
                    forumCookies['ipb_pass_hash']?.isNotEmpty != true) return;
                final ex =
                    await controller.getCookies('https://exhentai.org/') ?? {};
                if (pageContext.mounted &&
                    ModalRoute.of(pageContext)?.isCurrent == true) {
                  Navigator.pop(pageContext, {
                    ...forumCookies,
                    if (ex['igneous'] != null) 'igneous': ex['igneous']!
                  });
                }
              },
            ),
          ));
      if (mounted && session != null) await loginWithCookies(session);
    } else if (App.isDesktop && await DesktopWebview.isAvailable()) {
      var finished = false;
      DesktopWebview(
          initialUrl: loginUrl,
          onTitleChange: (_, view) async {
            if (finished) return;
            final cookies = await view.getCookies(forum);
            if (cookies['ipb_member_id']?.isNotEmpty != true ||
                cookies['ipb_pass_hash']?.isNotEmpty != true ||
                finished) return;
            finished = true;
            final ex = await view.getCookies('https://exhentai.org/');
            if (ex['igneous'] != null) cookies['igneous'] = ex['igneous']!;
            view.close();
            if (mounted) await loginWithCookies(cookies);
          }).open();
    } else {
      showToast(message: "Unsupported device".tl);
    }
  }

  void login(String id, String hash, String igneous, String star) {
    loginWithCookies({
      "ipb_member_id": id,
      "ipb_pass_hash": hash,
      if (igneous != "") "igneous": igneous,
      if (star != "") "star": star,
    });
  }

  Future<void> loginWithCookies(Map<String, String> input) async {
    if (logging) return;
    setState(() => logging = true);
    try {
      final session = normalizeEhCookies(input);
      final network = EhNetwork();
      final result = await network.verifySession(session);
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (result.error) {
        showToast(message: result.errorMessageWithoutNull);
        return;
      }
      network.installSession(session);
      Navigator.of(context).pop(result.data);
      showToast(message: "登录成功".tl);
    } on FormatException catch (e) {
      showToast(message: e.message);
    } catch (_) {
      if (mounted) showToast(message: '无法保存或验证登录，请重试');
    } finally {
      if (mounted) setState(() => logging = false);
    }
  }
}
