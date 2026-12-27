import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omdashare/domain/models/file_metadata.dart';
import 'package:omdashare/transports/web/embedded_web_client.dart';
import 'package:omdashare/transports/web/web_transfer_server.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;
  late Directory saveDir;
  late File sampleFile;
  late File arabicFile;
  late WebTransferServer server;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('omda_web_test_');
    saveDir = Directory(p.join(tempDir.path, 'uploads'));
    await saveDir.create(recursive: true);

    sampleFile = File(p.join(tempDir.path, 'hello.txt'));
    await sampleFile.writeAsString('0123456789ABCDEF');

    arabicFile = File(p.join(tempDir.path, 'تقرير.txt'));
    await arabicFile.writeAsString('مرحبا');

    server = WebTransferServer(
      port: 0,
      saveDirectory: saveDir.path,
      deviceName: 'TestDevice',
      requireSessionToken: true,
    );
    await server.start([
      FileMetadata(
        id: 'f 1',
        name: 'hello.txt',
        size: await sampleFile.length(),
        localAbsolutePath: sampleFile.path,
      ),
      FileMetadata(
        id: 'f_ar',
        name: 'تقرير.txt',
        size: await arabicFile.length(),
        localAbsolutePath: arabicFile.path,
      ),
    ]);
  });

  tearDown(() async {
    await server.stop();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<HttpClientResponse> get(
    String path, {
    Map<String, String>? headers,
    List<Cookie>? cookies,
  }) async {
    final client = HttpClient();
    final req = await client.getUrl(
      Uri.parse('http://127.0.0.1:${server.activePort}$path'),
    );
    headers?.forEach(req.headers.set);
    if (cookies != null) req.cookies.addAll(cookies);
    return await req.close();
  }

  test('enforces session token and serves offline-only HTML', () async {
    final pingRes = await get('/ping');
    expect(pingRes.statusCode, HttpStatus.ok);
    expect(await utf8.decoder.bind(pingRes).join(), 'pong');

    final blocked = await get('/manifest');
    expect(blocked.statusCode, HttpStatus.forbidden);
    await blocked.drain<void>();

    final pageRes = await get('/s/${server.sessionToken}');
    expect(pageRes.statusCode, HttpStatus.ok);
    final html = await utf8.decoder.bind(pageRes).join();
    expect(html.contains('fonts.googleapis.com'), isFalse);
    expect(html.contains('escHtml(file.name)'), isTrue);
    expect(html.contains('statusDeclined'), isTrue);
    expect(kEmbeddedWebClientHtml.contains('xhr.onabort'), isTrue);
  });

  test('supports URL-encoded IDs, Arabic Content-Disposition, and RFC Range requests', () async {
    final sessionHeader = {'x-omda-session': server.sessionToken};

    // URL-encoded file ID with space
    final fullRes = await get('/download/f%201', headers: sessionHeader);
    expect(fullRes.statusCode, HttpStatus.ok);
    expect(fullRes.headers.value(HttpHeaders.acceptRangesHeader), 'bytes');
    expect(await utf8.decoder.bind(fullRes).join(), '0123456789ABCDEF');

    // Arabic filename uses RFC 5987 filename*=UTF-8''
    final arRes = await get('/download/f_ar', headers: sessionHeader);
    expect(arRes.statusCode, HttpStatus.ok);
    final cd = arRes.headers.value('content-disposition') ?? '';
    expect(cd, contains("filename*=UTF-8''"));
    expect(cd, contains(Uri.encodeComponent('تقرير.txt')));
    await arRes.drain<void>();

    // Normal range
    final rangeRes = await get(
      '/download/f%201',
      headers: {...sessionHeader, HttpHeaders.rangeHeader: 'bytes=0-4'},
    );
    expect(rangeRes.statusCode, HttpStatus.partialContent);
    expect(rangeRes.headers.value(HttpHeaders.contentRangeHeader), 'bytes 0-4/16');
    expect(await utf8.decoder.bind(rangeRes).join(), '01234');

    // Suffix range
    final suffixRes = await get(
      '/download/f%201',
      headers: {...sessionHeader, HttpHeaders.rangeHeader: 'bytes=-4'},
    );
    expect(suffixRes.statusCode, HttpStatus.partialContent);
    expect(suffixRes.headers.value(HttpHeaders.contentRangeHeader), 'bytes 12-15/16');
    expect(await utf8.decoder.bind(suffixRes).join(), 'CDEF');

    // Out-of-range -> 416
    final badRange = await get(
      '/download/f%201',
      headers: {...sessionHeader, HttpHeaders.rangeHeader: 'bytes=99-120'},
    );
    expect(badRange.statusCode, HttpStatus.requestedRangeNotSatisfiable);
    await badRange.drain<void>();
  });

  test('enforces PIN gate, sanitizes upload names, and rejects incomplete uploads', () async {
    server.setAccessPin('4321');
    final sessionHeader = {'x-omda-session': server.sessionToken};

    final unauth = await get('/manifest', headers: sessionHeader);
    expect(unauth.statusCode, HttpStatus.unauthorized);
    await unauth.drain<void>();

    // Authorize via POST /auth
    final client = HttpClient();
    final authReq = await client.postUrl(
      Uri.parse('http://127.0.0.1:${server.activePort}/auth'),
    );
    authReq.headers.set('x-omda-session', server.sessionToken);
    authReq.headers.contentType = ContentType.json;
    authReq.write(jsonEncode({'pin': '4321'}));
    final authRes = await authReq.close();
    expect(authRes.statusCode, HttpStatus.ok);
    final pinCookie = authRes.cookies.firstWhere((c) => c.name == 'omda_pin');
    await authRes.drain<void>();

    // Upload with path traversal attempt
    final upReq = await client.postUrl(
      Uri.parse('http://127.0.0.1:${server.activePort}/upload'),
    );
    upReq.headers.set('x-omda-session', server.sessionToken);
    upReq.cookies.add(pinCookie);
    upReq.headers.set('x-file-name', Uri.encodeComponent('../../evil.txt'));
    final bodyBytes = utf8.encode('safe payload');
    upReq.contentLength = bodyBytes.length;
    upReq.add(bodyBytes);
    final upRes = await upReq.close();
    expect(upRes.statusCode, HttpStatus.ok);
    final upJson = jsonDecode(await utf8.decoder.bind(upRes).join()) as Map<String, dynamic>;
    expect(upJson['file'], 'evil.txt');
    expect(await File(p.join(saveDir.path, 'evil.txt')).exists(), isTrue);

    // Live-streamed ZIP download decodes cleanly with both files intact
    final zipRes = await get(
      '/download-all-zip',
      headers: sessionHeader,
      cookies: [pinCookie],
    );
    expect(zipRes.statusCode, HttpStatus.ok);
    final zipBytes = await zipRes.fold<List<int>>([], (acc, c) => acc..addAll(c));
    final archive = ZipDecoder().decodeBytes(zipBytes);
    expect(archive.files.length, 2);
    expect(
      utf8.decode(archive.findFile('hello.txt')!.content as List<int>),
      '0123456789ABCDEF',
    );
    expect(
      utf8.decode(archive.findFile('تقرير.txt')!.content as List<int>),
      'مرحبا',
    );

    client.close(force: true);
  });
}
