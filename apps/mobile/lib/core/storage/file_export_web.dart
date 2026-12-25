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
      return ExportResult(
        locationLabel: '已在新标签页打开可打印试卷（点击右上角「打印 / 保存为 PDF」即可）',
        openedInBrowser: true,
      );
    }
    return exportBytes(
      fileName: fileName,
      bytes: bytes,
      mimeType: 'text/html;charset=utf-8',
    );
  }
}

FileExportService createFileExportService() => WebFileExportService();
