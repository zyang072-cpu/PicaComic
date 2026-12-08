import 'dart:async';
import 'dart:convert';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:pica_comic/base.dart';
import 'package:pica_comic/components/components.dart';
import 'package:pica_comic/foundation/app.dart';
import 'package:pica_comic/foundation/ui_mode.dart';
import 'package:pica_comic/network/http_client.dart';
import 'package:pica_comic/tools/extensions.dart';
import 'package:pica_comic/tools/app_links.dart';
import 'package:pica_comic/tools/translations.dart';
import 'package:url_launcher/url_launcher_string.dart';

export 'package:flutter_inappwebview/flutter_inappwebview.dart' show WebUri, URLRequest;

extension WebviewExtension on InAppWebViewController{
  Future<Map<String, String>?> getCookies(String url) async{
    if(url.contains("https://")){
      url.replaceAll("https://", "");
    }
    if(url[url.length-1] == '/'){
      url = url.substring(0, url.length-1);
    }
    CookieManager cookieManager = CookieManager.instance();
    final cookies = await cookieManager.getCookies(url: WebUri(url));
    Map<String, String> res = {};
    for(var cookie in cookies){
      res[cookie.name] = cookie.value;
    }
    return res;
  }

  Future<String?> getUA() async{
    var res = await evaluateJavascript(source: "navigator.userAgent");
    if(res is String){
      if(res[0] == "'" || res[0] == "\"") {
        res = res.substring(1, res.length-1);
      }
    }
    return res is String ? res : null;
  }
}

class AppWebview extends StatefulWidget {
  const AppWebview({required this.initialUrl, this.onTitleChange,
    this.onNavigation, this.onPageLoaded, this.browseResults = false, this.windowId, this.singlePage = false, this.onStarted, super.key});

  final String initialUrl;

  final void Function(String title, InAppWebViewController controller)? onTitleChange;

  final bool Function(String url)? onNavigation;

  final void Function(InAppWebViewController controller)? onStarted;

  final void Function(String url, InAppWebViewController controller)? onPageLoaded;

  final bool browseResults;
  final int? windowId;
  final bool singlePage;

  @override
  State<AppWebview> createState() => _AppWebviewState();
}

class _AppWebviewState extends State<AppWebview> {
  InAppWebViewController? controller;

  String title = "Webview";

  double _progress = 0;
  bool _newWindow = true;
  bool _openingComic = false;
  static String? _appliedProxy;
  late final Future<void> _proxyReady = _configureAndroidProxy();

  Future<void> _configureAndroidProxy() async {
    if (!App.isAndroid) return;
    final manual = appdata.settings[8].trim();
    final proxy = manual.isEmpty || manual == '0' ? null : manual;
    if (proxy == _appliedProxy) return;
    if (!await WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)) {
      throw StateError('当前 Android System WebView 不支持应用代理，请更新 WebView 或使用系统 VPN');
    }
    final manager = ProxyController.instance();
    if (proxy == null) {
      await manager.clearProxyOverride();
    } else {
      await manager.setProxyOverride(settings: ProxySettings(proxyRules: [ProxyRule(url: proxy)]));
    }
    _appliedProxy = proxy;
  }

  bool _openComic(String? value) {
    if (!widget.browseResults || value == null || !mounted ||
        ModalRoute.of(context)?.isCurrent != true) return false;
    final uri = Uri.tryParse(value);
    if (uri == null) return false;
    if (_openingComic) return comicPageForLink(uri) != null;
    _openingComic = handleAppLinks(uri, from: context, showMessageWhenError: false,
        replace: widget.windowId != null && _newWindow);
    if (_openingComic) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openingComic = false);
    }
    return _openingComic;
  }

  Future<bool> _back() async {
    final web = controller;
    if (web != null && await web.canGoBack()) {
      await web.goBack();
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    bool useCustomAppBar = !UiMode.m1(context) && !widget.singlePage;

    final actions = [
      Tooltip(
        message: "More",
        child: IconButton(
          icon: const Icon(Icons.more_horiz),
          onPressed: (){
            showMenu(context: context, position: RelativeRect.fromLTRB(
                MediaQuery.of(context).size.width,
                0,
                MediaQuery.of(context).size.width,
                0
            ), items: [
              PopupMenuItem(
                child: Text("在浏览器中打开".tl),
                onTap: () async {
                  final url = (await controller?.getUrl())?.toString() ?? widget.initialUrl;
                  await launchUrlString(url, mode: LaunchMode.externalApplication);
                },
              ),
              PopupMenuItem(
                child: Text("复制链接".tl),
                onTap: () async => Clipboard.setData(ClipboardData(
                    text: (await controller?.getUrl())?.toString() ?? widget.initialUrl)),
              ),
              PopupMenuItem(
                child: Text("重新加载".tl),
                onTap: () => controller?.reload(),
              ),
            ]);
          },
        ),
      )
    ];

    Widget body = InAppWebView(
      windowId: widget.windowId,
      initialSettings: InAppWebViewSettings(
        supportMultipleWindows: widget.browseResults,

        javaScriptEnabled: true,
        domStorageEnabled: true,
        useShouldOverrideUrlLoading: true,
      ),
      initialUrlRequest: widget.windowId == null ? URLRequest(url: WebUri(widget.initialUrl)) : null,
      onCreateWindow: widget.browseResults ? (c, action) async {
        if (!mounted || ModalRoute.of(context)?.isCurrent != true) return false;
        if (_openComic(action.request.url?.toString())) return false;
        context.to(() => AppWebview(initialUrl: widget.initialUrl,
            windowId: action.windowId, browseResults: true));
        return true;
      } : null,
      onCloseWindow: widget.windowId == null ? null : (c) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
      },
      onLoadStart: (c, url) async {
        if (widget.windowId != null && _newWindow && _openComic(url?.toString())) {
          await c.stopLoading();
        }
      },
      onLoadStop: (c, url) {
        if (url?.scheme == 'https' || url?.scheme == 'http') _newWindow = false;
        widget.onPageLoaded?.call(url?.toString() ?? "", c);
      },
      onTitleChanged: (c, t){
        if(mounted){
          setState(() {
            title = t ?? "Webview";
          });
        }
        if (mounted) widget.onTitleChange?.call(title, c);
      },
      shouldOverrideUrlLoading: (c, r) async {
        if (widget.browseResults && r.isForMainFrame == true && _openComic(r.request.url?.toString())) {
          return NavigationActionPolicy.CANCEL;
        }
        var res = widget.onNavigation?.call(r.request.url?.toString() ?? "") ?? false;
        if(res) {
          return NavigationActionPolicy.CANCEL;
        } else {
          return NavigationActionPolicy.ALLOW;
        }
      },
      onWebViewCreated: (c){
        controller = c;
        widget.onStarted?.call(c);
      },
      onProgressChanged: (c, p){
        if(mounted){
          setState(() {
            _progress = p / 100;
          });
        }
      },
    );

    final webView = body;
    body = FutureBuilder<void>(future: _proxyReady, builder: (context, snapshot) {
      if (snapshot.hasError) return Center(child: Text('内置浏览器代理设置失败：${snapshot.error}'));
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      return webView;
    });
    body = Stack(
      children: [
        Positioned.fill(child: body),
        if(controller != null && _progress < 1.0)
          const Positioned.fill(child: IgnorePointer(child: Center(
              child: CircularProgressIndicator())))
      ],
    );

    final backButton = widget.browseResults ? BackButton(onPressed: () => Navigator.maybePop(context)) : null;
    if(useCustomAppBar){
      body = Column(
        children: [
          Appbar(
            leading: backButton,
            title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,),
            actions: actions,
          ),
          Expanded(child: body)
        ],
      );
    }

    final page = Scaffold(
      appBar: !useCustomAppBar ? AppBar(
        leading: backButton,
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,),
        actions: actions,
      ) : null,
      body: body
    );
    return widget.browseResults ? WillPopScope(onWillPop: _back, child: page) : page;
  }
}

class DesktopWebview {
  static Future<bool> isAvailable() => WebviewWindow.isWebviewAvailable();

  final String initialUrl;

  final void Function(String title, DesktopWebview controller)? onTitleChange;

  final void Function(String url, DesktopWebview webview)? onNavigation;

  final void Function(DesktopWebview controller)? onStarted;

  final void Function()? onClose;

  DesktopWebview({
    required this.initialUrl,
    this.onTitleChange,
    this.onNavigation,
    this.onStarted,
    this.onClose
  });

  Webview? _webview;

  String? _ua;

  String? title;

  void onMessage(String message) {
    var json = jsonDecode(message);
    if(json is Map){
      if(json["id"] == "document_created"){
        title = json["data"]["title"];
        _ua = json["data"]["ua"];
        onTitleChange?.call(title!, this);
      }
    }
  }

  String? get userAgent => _ua;

  Timer? timer;

  void _runTimer() {
    timer ??= Timer.periodic(const Duration(seconds: 2), (t) async {
      const js = '''
        function collect() {
          if(document.readyState === 'loading') {
            return '';
          }
          let data = {
            id: "document_created",
            data: {
              title: document.title,
              url: location.href,
              ua: navigator.userAgent
            }
          };
          return data;
        }
        collect();
      ''';
      if(_webview != null) {
        onMessage(await evaluateJavascript(js) ?? '');
      }
    });
  }

  void open() async {
    _webview = await WebviewWindow.create(configuration: CreateConfiguration(
      useWindowPositionAndSize: true,
      userDataFolderWindows: "${App.dataPath}\\webview",
      title: "webview",
      proxy: proxyHttpOverrides?.proxyStr,
    ));
    _webview!.addOnWebMessageReceivedCallback(onMessage);
    _webview!.setOnNavigation((s) => onNavigation?.call(s, this));
    _webview!.launch(initialUrl, triggerOnUrlRequestEvent: false);
    _runTimer();
    _webview!.onClose.then((value) {
      _webview = null;
      timer?.cancel();
      timer = null;
      onClose?.call();
    });
    Future.delayed(const Duration(milliseconds: 200), () {
      onStarted?.call(this);
    });
  }

  Future<String?> evaluateJavascript(String source) {
    return _webview!.evaluateJavaScript(source);
  }

  Future<Map<String, String>> getCookies(String url) async{
    var allCookies = await _webview!.getAllCookies();
    var res = <String, String>{};
    for(var c in allCookies) {
      if(_cookieMatch(url, c.domain)){
        res[_removeCode0(c.name)] = _removeCode0(c.value);
      }
    }
    return res;
  }

  String _removeCode0(String s) {
    var codeUints = List<int>.from(s.codeUnits);
    codeUints.removeWhere((e) => e == 0);
    return String.fromCharCodes(codeUints);
  }

  bool _cookieMatch(String url, String domain) {
    domain = _removeCode0(domain);
    var host = Uri.parse(url).host;
    var acceptedHost = _getAcceptedDomains(host);
    return acceptedHost.contains(domain.removeAllBlank);
  }

  List<String> _getAcceptedDomains(String host) {
    var acceptedDomains = <String>[host];
    var hostParts = host.split(".");
    for (var i = 0; i < hostParts.length - 1; i++) {
      acceptedDomains.add(".${hostParts.sublist(i).join(".")}");
    }
    return acceptedDomains;
  }

  void close() {
    _webview?.close();
    _webview = null;
  }
}
