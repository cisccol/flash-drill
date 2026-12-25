import 'dart:convert';

import 'package:path/path.dart' as p;

void validateMediaPath(String? path) {
  if (path == null) return;
  if (path.isEmpty ||
      p.posix.isAbsolute(path) ||
      p.windows.isAbsolute(path) ||
      path.contains(r'\') ||
      path.contains(':') ||
      path.contains('\u0000') ||
      path
          .split('/')
          .any((part) => part.isEmpty || part == '..' || part == '.')) {
    throw ArgumentError.value(path, 'path', 'Use a relative media path.');
  }
}

void validateMediaPaths(String pathsJson) {
  final paths = jsonDecode(pathsJson);
  if (paths is! List || paths.any((path) => path is! String)) {
    throw const FormatException('Expected a JSON list of media paths.');
  }
  for (final path in paths.cast<String>()) {
    validateMediaPath(path);
  }
}
