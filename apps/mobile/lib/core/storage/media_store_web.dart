import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../database/repository_support.dart';
import 'media_store.dart';

class MemoryWebMediaStore implements MediaStore {
  final Map<String, Uint8List> _memory = {};
  final SharedPreferencesAsync _prefs = SharedPreferencesAsync();
  static const _prefix = 'media_blob:';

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
    validateMediaPath(relativePath);
    _memory[relativePath] = bytes;
    // Persist moderately sized preview images in local storage when possible.
    if (bytes.length <= 512 * 1024) {
      try {
        await _prefs.setString('$_prefix$relativePath', base64Encode(bytes));
      } on Object {
        // Ignore storage quota errors in web preview.
      }
    }
  }

  @override
  Future<Uint8List?> readBytes(String relativePath) async {
    validateMediaPath(relativePath);
    if (_memory[relativePath] case final cached?) return cached;
    try {
      final encoded = await _prefs.getString('$_prefix$relativePath');
      if (encoded != null && encoded.isNotEmpty) {
        final decoded = base64Decode(encoded);
        _memory[relativePath] = decoded;
        return decoded;
      }
    } on Object {
      return null;
    }
    return null;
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
    validateMediaPath(relativePath);
    _memory.remove(relativePath);
    try {
      await _prefs.remove('$_prefix$relativePath');
    } on Object {
      // Ignore cleanup errors.
    }
  }
}

MediaStore createMediaStore() => MemoryWebMediaStore();
