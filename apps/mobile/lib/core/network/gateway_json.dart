part of 'gateway_dtos.dart';

JsonObject _object(Object? value, Set<String> keys) {
  if (value is! Map<String, Object?> ||
      value.keys.any((key) => !keys.contains(key))) {
    throw const FormatException('Unexpected JSON object fields');
  }
  return value;
}

T _typed<T>(Object? value) {
  if (value is! T) throw FormatException('Expected $T');
  return value;
}

String _nonBlank(Object? value) {
  final text = _typed<String>(value);
  if (text.trim().isEmpty) {
    throw const FormatException('Expected nonblank text');
  }
  return text;
}

int _integer(Object? value, {int? min, int? max}) {
  final number = _typed<int>(value);
  if ((min != null && number < min) || (max != null && number > max)) {
    throw const FormatException('Integer is outside the contract range');
  }
  return number;
}

List<T> _list<T>(
  Object? value,
  T Function(Object?) parse, {
  int min = 0,
  int? max,
}) {
  final items = _typed<List<Object?>>(value);
  if (items.length < min || (max != null && items.length > max)) {
    throw const FormatException('Array length is outside the contract range');
  }
  return List.unmodifiable(items.map(parse));
}

final _imageAlphabet = RegExp(r'^[A-Za-z0-9+/]+={0,2}$');
final _whitespace = RegExp(r'\s');

String _base64Image(Object? value) {
  final text = _typed<String>(value);
  final padding = text.endsWith('==')
      ? 2
      : text.endsWith('=')
      ? 1
      : 0;
  if (text.length < 4 ||
      text.length % 4 != 0 ||
      text.length - padding < 2 ||
      !_imageAlphabet.hasMatch(text) ||
      _whitespace.hasMatch(text)) {
    throw const FormatException('Expected standard padded base64 image data');
  }
  return text;
}

T _wireEnum<T>(Iterable<T> values, Object? wire, String Function(T) name) {
  for (final value in values) {
    if (name(value) == wire) return value;
  }
  throw const FormatException('Unexpected enum value');
}
