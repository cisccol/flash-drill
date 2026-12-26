import 'package:flutter_test/flutter_test.dart';
import 'package:smart_mistake_book/app/app_providers.dart';

void main() {
  group('isLocalPreviewHost', () {
    for (final host in ['localhost', '127.0.0.1']) {
      test('allows the local preview host $host', () {
        expect(isLocalPreviewHost(host), isTrue);
      });
    }

    for (final host in [
      '10.70.206.46',
      '192.168.1.5',
      'app.example.com',
      'localhost.example.com',
      '127.0.0.2',
      '::1',
    ]) {
      test('uses the offline default for $host', () {
        expect(isLocalPreviewHost(host), isFalse);
      });
    }
  });
}
