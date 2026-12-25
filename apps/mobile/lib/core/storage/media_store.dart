import 'dart:typed_data';

import 'media_store_io.dart'
    if (dart.library.js_interop) 'media_store_web.dart' as platform;

abstract interface class MediaStore {
  Future<String> saveImage(
    Uint8List bytes, {
    required String bucket,
    String extension = 'jpg',
  });

  Future<void> writeRelative(String relativePath, Uint8List bytes);
  Future<Uint8List?> readBytes(String relativePath);
  Future<Map<String, Uint8List>> readAllReferenced(Iterable<String> paths);
  Future<void> delete(String relativePath);
}

MediaStore createPlatformMediaStore() => platform.createMediaStore();
