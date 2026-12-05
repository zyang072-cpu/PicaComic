import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:path/path.dart' as p;
import 'package:pica_comic/foundation/app.dart';
import 'package:pica_comic/foundation/log.dart';
import 'package:pica_comic/network/download.dart';
import 'package:pica_comic/network/local_comic.dart';
import 'package:pica_comic/pages/download_page.dart';

class LocalComicImportPage extends StatefulWidget {
  const LocalComicImportPage({super.key});
  @override
  State<LocalComicImportPage> createState() => _LocalComicImportPageState();
}

class _LocalComicImportPageState extends State<LocalComicImportPage> {
  final _title = TextEditingController();
  bool _busy = false;
  String? _message;
  LocalDownloadedComic? _imported;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _import(bool archive) async {
    setState(() {
      _busy = true;
      _message = null;
      _imported = null;
    });
    String? source;
    Directory? stagedDirectory;
    File? stagedArchive;
    String? title;
    try {
      if (archive) {
        if (App.isMobile) {
          source = await FlutterFileDialog.pickFile(
              params: const OpenFileDialogParams(
                  fileExtensionsFilter: ['zip', 'cbz']));
        } else {
          source = (await openFile(acceptedTypeGroups: [
            const XTypeGroup(label: '漫画压缩包', extensions: ['zip', 'cbz'])
          ]))
              ?.path;
        }
        if (source == null) return;
        if (App.isAndroid) {
          final cache = await Directory(App.cachePath).resolveSymbolicLinks();
          final selectedPath = await File(source).resolveSymbolicLinks();
          if (p.isWithin(cache, selectedPath)) {
            stagedArchive = File(selectedPath);
          }
        }
        if (!['.zip', '.cbz'].contains(p.extension(source).toLowerCase())) {
          throw const FormatException('请选择 ZIP 或 CBZ 漫画压缩包');
        }
        title = p.basenameWithoutExtension(source);
      } else if (App.isAndroid) {
        final selected = await const MethodChannel('pica_comic/local_import')
            .invokeMapMethod<String, dynamic>('pickDirectory');
        if (selected == null) return;
        source = selected['path'] as String;
        title = selected['name'] as String;
        stagedDirectory = Directory(source);
      } else {
        source = await getDirectoryPath();
        if (source == null) return;
        title = p.basename(source);
      }
      final customTitle = _title.text.trim();
      final comic = await DownloadManager().importLocalComic(
          source, customTitle.isEmpty ? title : customTitle,
          archive: archive);
      StateController.findOrNull<DownloadPageLogic>()?.refresh();
      if (mounted) {
        setState(() {
          _imported = comic;
          _message = '已导入：${comic.name}（${comic.eps.length} 章）';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _message = '导入失败：$e';
        });
      }
    } finally {
      try {
        if (stagedDirectory != null && await stagedDirectory.exists()) {
          await stagedDirectory.delete(recursive: true);
        }
        if (stagedArchive != null && await stagedArchive.exists()) {
          await stagedArchive.delete();
        }
      } catch (error) {
        Log.error(
            'Local import', 'Failed to clean selected-file cache: $error');
      }
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_busy,
        child: Scaffold(
          appBar: AppBar(title: const Text('导入本地漫画')),
          body: ListView(padding: const EdgeInsets.all(20), children: [
            const Text('导入后可在下载页离线阅读。一个压缩包或文件夹作为一本漫画，子文件夹作为章节。'),
            const SizedBox(height: 20),
            TextField(
                controller: _title,
                enabled: !_busy,
                decoration: const InputDecoration(
                    labelText: '漫画名称（可选）',
                    hintText: '留空时使用文件名或文件夹名',
                    border: OutlineInputBorder())),
            const SizedBox(height: 20),
            FilledButton.icon(
                onPressed: _busy ? null : () => _import(true),
                icon: const Icon(Icons.folder_zip_outlined),
                label: const Text('选择 ZIP / CBZ')),
            const SizedBox(height: 12),
            OutlinedButton.icon(
                onPressed: _busy ? null : () => _import(false),
                icon: const Icon(Icons.folder_open),
                label: const Text('选择漫画文件夹')),
            const SizedBox(height: 20),
            if (_busy)
              const Column(children: [
                CircularProgressIndicator(),
                SizedBox(height: 12),
                Text('正在读取并导入…')
              ]),
            if (_message != null) SelectableText(_message!),
            if (_imported != null)
              Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: FilledButton(
                      onPressed: () => _imported!.read(),
                      child: const Text('开始阅读'))),
            const SizedBox(height: 20),
            const Text(
                '支持 JPG、PNG、WebP、GIF、BMP、AVIF 图片，按文件名中的数字排序。原文件会保留，请预留导入副本所需的存储空间。'),
          ]),
        ),
      );
}
