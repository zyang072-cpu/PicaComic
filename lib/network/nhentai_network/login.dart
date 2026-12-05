import 'dart:async';
import 'package:flutter/material.dart';
import 'package:pica_comic/components/components.dart';
import 'package:pica_comic/foundation/app.dart';
import 'package:pica_comic/pages/webview.dart';
import 'nhentai_main_network.dart';
import 'session.dart';

Future<void> nhLogin(BuildContext context) async {
  final network = NhentaiNetwork();
  if (!context.mounted) return;
  if (Uri.tryParse(network.baseUrl)?.host != 'nhentai.net') {
    showToast(message: '网页登录仅适用于 nhentai.net');
    return;
  }
  const site = 'https://nhentai.net/';
  const loginUrl = '${site}login/?next=/';
  final useKey = await showDialog<bool>(
      context: context,
      builder: (dialog) =>
          SimpleDialog(title: const Text('登录 nhentai'), children: [
            SimpleDialogOption(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('使用网页登录')),
            SimpleDialogOption(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('使用个人 API Key')),
          ]));
  if (useKey == null || !context.mounted) return;
  if (useKey) {
    var key = '';
    final value = await showDialog<String>(
        context: context,
        builder: (dialog) => AlertDialog(
                title: const Text('个人 API Key'),
                content: TextField(
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (text) => key = text.trim(),
                  decoration:
                      const InputDecoration(labelText: 'nhentai.net API Key'),
                ),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialog),
                      child: const Text('取消')),
                  TextButton(
                      onPressed: () {
                        if (key.isNotEmpty) Navigator.pop(dialog, key);
                      },
                      child: const Text('验证')),
                ]));
    if (value == null) return;
    final result = await network.saveSession({}, key: value);
    if (result.error) showToast(message: result.errorMessageWithoutNull);
    return;
  }
  Map<String, String>? session;
  if (App.isMobile) {
    session = await context.to<Map<String, String>>(() => Builder(
          builder: (pageContext) => AppWebview(
            initialUrl: loginUrl,
            singlePage: true,
            onPageLoaded: (url, controller) async {
              final uri = Uri.tryParse(url);
              if (uri?.host != 'nhentai.net' || uri!.path.startsWith('/login'))
                return;
              final cookies = await controller.getCookies(site) ?? {};
              if (hasNhSession(cookies) &&
                  pageContext.mounted &&
                  ModalRoute.of(pageContext)?.isCurrent == true) {
                Navigator.pop(pageContext, cookies);
              }
            },
          ),
        ));
  } else if (App.isDesktop && await DesktopWebview.isAvailable()) {
    final result = Completer<Map<String, String>?>();
    DesktopWebview(
        initialUrl: loginUrl,
        onTitleChange: (_, view) async {
          if (result.isCompleted) return;
          final cookies = await view.getCookies(site);
          if (hasNhSession(cookies) && !result.isCompleted) {
            result.complete(cookies);
            view.close();
          }
        },
        onClose: () {
          if (!result.isCompleted) result.complete(null);
        }).open();
    session = await result.future;
  } else {
    showToast(message: '当前设备不支持网页登录');
  }
  if (session != null) {
    final result = await network.saveSession(session);
    if (result.error) showToast(message: result.errorMessageWithoutNull);
  }
}
