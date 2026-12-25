import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'file_export.dart';

class IoFileExportService implements FileExportService {
  @override
  Future<ExportResult> exportBytes({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    final dir = await getApplicationDocumentsDirectory();
    final exportDir = Directory(p.join(dir.path, 'exports'));
    await exportDir.create(recursive: true);
    final file = File(p.join(exportDir.path, fileName));
    await file.writeAsBytes(bytes, flush: true);
    return ExportResult(locationLabel: file.path);
  }

  @override
  Future<ExportResult> exportPrintableHtml({
    required String fileName,
    required String htmlContent,
  }) => exportBytes(
    fileName: fileName,
    bytes: Uint8List.fromList(utf8.encode(htmlContent)),
    mimeType: 'text/html;charset=utf-8',
  );
}

FileExportService createFileExportService() => IoFileExportService();
