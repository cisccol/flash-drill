import 'dart:typed_data';

import 'file_export_io.dart'
    if (dart.library.js_interop) 'file_export_web.dart' as platform;

class ExportResult {
  const ExportResult({required this.locationLabel, this.openedInBrowser = false});
  final String locationLabel;
  final bool openedInBrowser;
}

abstract interface class FileExportService {
  Future<ExportResult> exportBytes({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  });

  Future<ExportResult> exportPrintableHtml({
    required String fileName,
    required String htmlContent,
  });
}

FileExportService createPlatformFileExportService() =>
    platform.createFileExportService();
