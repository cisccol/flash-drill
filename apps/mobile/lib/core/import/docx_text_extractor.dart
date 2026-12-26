import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Extracts the main document text without interpreting Word formatting.
class DocxTextExtractor {
  const DocxTextExtractor();

  static String extractText(Uint8List bytes) {
    try {
      final decoder = ZipDecoder();
      final archive = decoder.decodeBytes(bytes);
      final encrypted = decoder.directory.fileHeaders.any(
        (entry) => ((entry.file?.flags ?? 0) & 1) != 0,
      );
      final file = archive.findFile('word/document.xml');
      if (encrypted || file == null || !file.isFile) {
        throw const FormatException();
      }
      final content = file.content as List<int>;
      if (getCrc32(content) != file.crc32) throw const FormatException();
      return _readDocument(utf8.decode(content));
    } on Exception {
      throw _invalidDocx;
    } on ArgumentError {
      throw _invalidDocx;
    } on StateError {
      throw _invalidDocx;
    }
  }

  static const _invalidDocx = FormatException(
    '无法读取 Word 文档，请选择有效且未加密的 .docx 文件。',
  );

  static String _readDocument(String xml) {
    final paragraphs = <String>[];
    var paragraph = StringBuffer();
    final elements = <String>[];
    var hasDocument = false;
    var position = xml.startsWith('\uFEFF') ? 1 : 0;
    for (final token in _xmlToken.allMatches(xml, position)) {
      if (position != token.start) throw const FormatException();
      position = token.end;
      if (token.group(1) case final cdata?) {
        if (elements.lastOrNull == 'w:t') paragraph.write(cdata);
      } else if (token.group(3) case final name?) {
        if (token.group(2) == '/') {
          if (elements.isEmpty || elements.removeLast() != name) {
            throw const FormatException();
          }
          if (name == 'w:p') {
            paragraphs.add(paragraph.toString().trim());
            paragraph = StringBuffer();
          }
          continue;
        }
        if (elements.isEmpty) {
          if (hasDocument || name != 'w:document') {
            throw const FormatException();
          }
          hasDocument = true;
        }
        if (name == 'w:br' || name == 'w:cr') paragraph.write('\n');
        if (name == 'w:tab') paragraph.write(' ');
        if (token.group(4) == '/') {
          if (name == 'w:p') paragraphs.add('');
        } else {
          elements.add(name);
        }
      } else if (token.group(5) case final text?) {
        if (elements.lastOrNull == 'w:t') {
          paragraph.write(text.replaceAllMapped(_entity, _decodeEntity));
        } else if (elements.isEmpty && text.trim().isNotEmpty) {
          throw const FormatException();
        }
      }
    }
    if (!hasDocument || elements.isNotEmpty || position != xml.length) {
      throw const FormatException();
    }
    return paragraphs.join('\n').trim();
  }
}

final _xmlToken = RegExp(
  r'<\?[\s\S]*?\?>|<!--[\s\S]*?-->|<!\[CDATA\[([\s\S]*?)\]\]>|'
  r'''<(/?)([\w:.-]+)(?:\s+[\w:.-]+\s*=\s*(?:"[^"]*"|'[^']*'))*\s*(/?)>|([^<]+)''',
);
final _entity = RegExp(r'&(#x[\da-fA-F]+|#\d+|amp|lt|gt|quot|apos);');

String _decodeEntity(Match match) {
  final value = match[1]!;
  switch (value) {
    case 'amp':
      return '&';
    case 'lt':
      return '<';
    case 'gt':
      return '>';
    case 'quot':
      return '"';
    case 'apos':
      return "'";
    default:
      final hex = value.startsWith('#x');
      final code = int.parse(
        value.substring(hex ? 2 : 1),
        radix: hex ? 16 : 10,
      );
      if (code > 0x10FFFF || (code >= 0xD800 && code <= 0xDFFF)) {
        throw const FormatException();
      }
      return String.fromCharCode(code);
  }
}
