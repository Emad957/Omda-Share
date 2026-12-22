import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:omdashare/domain/models/file_metadata.dart';
import 'package:omdashare/transports/web/web_transfer_server.dart';

/// Prints what `GET /` actually returns, so "the page did not change" can be
/// checked against the served bytes instead of a screenshot.
///
/// Run with: flutter test test/web_page_check_tool.dart
void main() {
  test('served web page fingerprint', () async {
    final tempDir = await Directory.systemTemp.createTemp('omda_web_check_');
    final saveDir = Directory('${tempDir.path}/saved')..createSync();
    final server = WebTransferServer(port: 0, saveDirectory: saveDir.path);
    final client = HttpClient();

    try {
      await server.start(<FileMetadata>[]);
      final request =
          await client.getUrl(Uri.parse('http://127.0.0.1:${server.activePort}/'));
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();

      // ignore: avoid_print
      print('STATUS=${response.statusCode} LENGTH=${body.length}');
      for (final marker in <String>[
        'الملفات المشتركة',
        'إرسال ملفات',
        'Cairo',
        '#1D4ED8',
        '#F6F6F4',
        '#0EA5E9',
        '#F97316',
        'Flash Drop',
      ]) {
        // ignore: avoid_print
        print('${body.contains(marker) ? 'YES' : 'no '}  $marker');
      }

      expect(response.statusCode, HttpStatus.ok);
      expect(body.contains('الملفات المشتركة'), isTrue,
          reason: 'served page is not the redesigned one');
      expect(body.length, greaterThan(20000));
    } finally {
      client.close(force: true);
      await server.stop();
      await tempDir.delete(recursive: true);
    }
  });
}
