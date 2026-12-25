import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'file_export.dart';

class WebFileExportService implements FileExportService {
  @override
  Future<ExportResult> exportBytes({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    final blob = web.Blob(
      <JSAny>[bytes.toJS].toJS,
      web.BlobPropertyBag(type: mimeType),
    );
    final url = web.URL.createObjectURL(blob);
    final anchor = web.document.createElement('a') as web.HTMLAnchorElement
      ..href = url
      ..download = fileName
      ..style.display = 'none';
    web.document.body?.appendChild(anchor);
    anchor.click();
    anchor.remove();
    web.URL.revokeObjectURL(url);
    return ExportResult(locationLabel: '已通过浏览器下载：$fileName');
  }

  @override
  Future<ExportResult> exportPrintableHtml({
    required String fileName,
    required String htmlContent,
  }) async {
    final bytes = Uint8List.fromList(utf8.encode(htmlContent));
    final blob = web.Blob(
      <JSAny>[bytes.toJS].toJS,
      web.BlobPropertyBag(type: 'text/html;charset=utf-8'),
    );
    final url = web.URL.createObjectURL(blob);
    final opened = web.window.open(url, '_blank');
    if (opened != null) {
      Future<void>.delayed(
        const Duration(seconds: 60),
        () => web.URL.revokeObjectURL(url),
      );
      return const ExportResult(
        locationLabel: '已在新标签页打开可打印试卷（点击右上角「打印 / 保存为 PDF」即可）',
        openedInBrowser: true,
      );
    }
    web.URL.revokeObjectURL(url);
    final downloaded = await exportBytes(
      fileName: fileName,
      bytes: bytes,
      mimeType: 'text/html;charset=utf-8',
    );
    return ExportResult(
      locationLabel: '浏览器拦截了新标签页，已为你直接下载试卷文件（双击打开即可打印为 PDF）：${downloaded.locationLabel}',
    );
  }
}

FileExportService createFileExportService() => WebFileExportService();
