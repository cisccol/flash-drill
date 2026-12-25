import 'package:unorm_dart/unorm_dart.dart' as unicode;

part 'case_folding.dart';

// Python's Unicode whitespace set, including the four ASCII separators.
final _space = RegExp(
  r'[\u0009-\u000D\u001C-\u0020\u0085\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000]',
);

String normalizeTagName(String name) {
  final normalized = unicode.nfkc(name);
  return normalized.runes
      .map((rune) {
        return _caseFoldExceptions[rune] ??
            String.fromCharCode(rune).toLowerCase();
      })
      .join()
      .replaceAll(_space, '');
}
