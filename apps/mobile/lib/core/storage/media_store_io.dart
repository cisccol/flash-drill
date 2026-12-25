import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../database/repository_support.dart';
import 'media_store.dart';

class IoMediaStore implements MediaStore {
  IoMediaStore({Future<Directory> Function()? rootDirectory})
    : _rootDirectory = rootDirectory ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _rootDirectory;

  Future<File> _resolve(String relativePath) async {
    validateMediaPath(relativePath);
    final root = await _rootDirectory();
    final parts = relativePath.split('/');
    return File(p.joinAll([root.path, ...parts]));
  }

  @override
  Future<String> saveImage(
    Uint8List bytes, {
    required String bucket,
    String extension = 'jpg',
  }) async {
    final safeExt = extension.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final ext = safeExt.isEmpty ? 'jpg' : safeExt;
    final relativePath = 'media/$bucket/${const Uuid().v4()}.$ext';
    await writeRelative(relativePath, bytes);
    return relativePath;
  }

  @override
  Future<void> writeRelative(String relativePath, Uint8List bytes) async {
    final file = await _resolve(relativePath);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
  }

  @override
  Future<Uint8List?> readBytes(String relativePath) async {
    final file = await _resolve(relativePath);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  @override
  Future<Map<String, Uint8List>> readAllReferenced(
    Iterable<String> paths,
  ) async {
    final result = <String, Uint8List>{};
    for (final path in paths.toSet()) {
      if (path.isEmpty) continue;
      final bytes = await readBytes(path);
      if (bytes != null) result[path] = bytes;
    }
    return result;
  }

  @override
  Future<void> delete(String relativePath) async {
    final file = await _resolve(relativePath);
    if (await file.exists()) {
      await file.delete();
    }
  }
}

MediaStore createMediaStore() => IoMediaStore();
