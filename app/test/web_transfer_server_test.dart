import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omdashare/domain/models/file_metadata.dart';
import 'package:omdashare/transports/web/web_transfer_server.dart';

void main() {
  late Directory tempDir;
  late Directory saveDir;
  late WebTransferServer server;
  late HttpClient client;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('omda_web_test_');
    saveDir = Directory('${tempDir.path}/saved')..createSync();
    client = HttpClient();
    server = WebTransferServer(port: 0, saveDirectory: saveDir.path);
  });

  tearDown(() async {
    client.close(force: true);
    await server.stop();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('WebTransferServer serves embedded HTML, manifest, 1MB file with range, and accepts uploads', () async {
    // 1. Prepare sample files including a 1 MB file
    final file1 = File('${tempDir.path}/doc1.txt')..writeAsStringSync('Hello OmdaShare Web!');
    final file1MbBytes = Uint8List.fromList(List.generate(1024 * 1024, (i) => i % 256));
    final file1Mb = File('${tempDir.path}/sample_1mb.dat')..writeAsBytesSync(file1MbBytes);

    final sharedFiles = [
      FileMetadata(
        id: 'f1',
        name: 'doc1.txt',
        size: await file1.length(),
        localAbsolutePath: file1.path,
      ),
      FileMetadata(
        id: 'f2',
        name: 'sample_1mb.dat',
        size: await file1Mb.length(),
        localAbsolutePath: file1Mb.path,
      ),
    ];

    await server.start(sharedFiles);
    expect(server.isRunning, isTrue);
    expect(server.sessionToken.length, 8);
    final port = server.activePort;
    expect(port, isNotNull);

    // 1b. Root / without session token must return 403 Forbidden
    final reqRootBlocked = await client.getUrl(Uri.parse('http://127.0.0.1:$port/'));
    final respRootBlocked = await reqRootBlocked.close();
    expect(respRootBlocked.statusCode, HttpStatus.forbidden);
    await respRootBlocked.drain<void>();

    // 2. Test GET /s/<token> (Embedded web client + session cookie)
    final reqIndex = await client.getUrl(
      Uri.parse('http://127.0.0.1:$port/s/${server.sessionToken}'),
    );
    final respIndex = await reqIndex.close();
    expect(respIndex.statusCode, HttpStatus.ok);
    expect(respIndex.headers.contentType?.mimeType, 'text/html');
    final sessionCookie = respIndex.cookies.firstWhere((c) => c.name == 'omda_session');
    final htmlBody = await utf8.decoder.bind(respIndex).join();
    expect(htmlBody.contains('OmdaShare'), isTrue);
    expect(htmlBody.contains('loadManifest'), isTrue);
    expect(htmlBody.contains('handleFiles'), isTrue);

    // 3. Test GET /ping (Reachability probe)
    final reqPing = await client.getUrl(Uri.parse('http://127.0.0.1:$port/ping'));
    final respPing = await reqPing.close();
    expect(respPing.statusCode, HttpStatus.ok);
    final pingBody = await utf8.decoder.bind(respPing).join();
    expect(pingBody, 'pong');

    // 4. Test GET /manifest
    final reqManifest = await client.getUrl(Uri.parse('http://127.0.0.1:$port/manifest'));
    reqManifest.cookies.add(sessionCookie);
    final respManifest = await reqManifest.close();
    expect(respManifest.statusCode, HttpStatus.ok);
    final manifestBody = await utf8.decoder.bind(respManifest).join();
    final manifestJson = jsonDecode(manifestBody) as Map<String, dynamic>;
    expect(manifestJson['count'], 2);

    // 5. Test GET /download/f2 (1MB file full download)
    final reqDownload = await client.getUrl(Uri.parse('http://127.0.0.1:$port/download/f2'));
    reqDownload.cookies.add(sessionCookie);
    final respDownload = await reqDownload.close();
    expect(respDownload.statusCode, HttpStatus.ok);
    expect(respDownload.contentLength, 1024 * 1024);

    final downloadedBytesBuilder = BytesBuilder();
    await for (final chunk in respDownload) {
      downloadedBytesBuilder.add(chunk);
    }
    expect(downloadedBytesBuilder.toBytes().length, 1024 * 1024);

    // 6. Test GET /download/f2 with HTTP Range (Partial Content 206)
    final reqRange = await client.getUrl(Uri.parse('http://127.0.0.1:$port/download/f2'));
    reqRange.cookies.add(sessionCookie);
    reqRange.headers.set('Range', 'bytes=0-999');
    final respRange = await reqRange.close();
    expect(respRange.statusCode, HttpStatus.partialContent);
    expect(respRange.contentLength, 1000);
    await respRange.drain<void>();

    // 7. Test GET /download-all-zip
    final reqZip = await client.getUrl(Uri.parse('http://127.0.0.1:$port/download-all-zip'));
    reqZip.cookies.add(sessionCookie);
    final respZip = await reqZip.close();
    expect(respZip.statusCode, HttpStatus.ok);
    expect(respZip.headers.contentType?.mimeType, 'application/zip');

    final zipBytesBuilder = BytesBuilder();
    await for (final chunk in respZip) {
      zipBytesBuilder.add(chunk);
    }
    final zipArchive = ZipDecoder().decodeBytes(zipBytesBuilder.toBytes());
    expect(zipArchive.files.length, 2);

    // 8. Test POST /upload (Upload from web client)
    final uploadBytes = utf8.encode('Hello from Android Browser!');
    final reqUpload = await client.postUrl(Uri.parse('http://127.0.0.1:$port/upload'));
    reqUpload.cookies.add(sessionCookie);
    reqUpload.headers.set('x-file-name', Uri.encodeComponent('phone_photo.jpg'));
    reqUpload.add(uploadBytes);
    final respUpload = await reqUpload.close();
    expect(respUpload.statusCode, HttpStatus.ok);
    await respUpload.drain<void>();

    final savedFile = File('${saveDir.path}/phone_photo.jpg');
    expect(await savedFile.exists(), isTrue);
    expect(await savedFile.readAsString(), 'Hello from Android Browser!');
  });

  test('WebTransferServer enforces PIN auth, sanitizes traversal filenames, and avoids overwrite', () async {
    final sample = File('${tempDir.path}/secret.txt')..writeAsStringSync('top secret');
    final guarded = WebTransferServer(
      port: 0,
      saveDirectory: saveDir.path,
      accessPin: '4829',
    );

    try {
      await guarded.start([
        FileMetadata(
          id: 's1',
          name: 'secret.txt',
          size: await sample.length(),
          localAbsolutePath: sample.path,
        ),
      ]);
      final port = guarded.activePort!;
      final sessionHeader = guarded.sessionToken;

      // Unauthenticated manifest must return 401
      final unauthReq = await client.getUrl(Uri.parse('http://127.0.0.1:$port/manifest'));
      unauthReq.headers.set('x-omda-session', sessionHeader);
      final unauthResp = await unauthReq.close();
      expect(unauthResp.statusCode, HttpStatus.unauthorized);
      await unauthResp.drain<void>();

      // Auth with wrong PIN must fail
      final badAuth = await client.postUrl(Uri.parse('http://127.0.0.1:$port/auth'));
      badAuth.headers.set('x-omda-session', sessionHeader);
      badAuth.write(jsonEncode({'pin': '0000'}));
      final badResp = await badAuth.close();
      expect(badResp.statusCode, HttpStatus.unauthorized);
      await badResp.drain<void>();

      // Auth with right PIN returns cookie and allows manifest
      final goodAuth = await client.postUrl(Uri.parse('http://127.0.0.1:$port/auth'));
      goodAuth.headers.set('x-omda-session', sessionHeader);
      goodAuth.write(jsonEncode({'pin': '4829'}));
      final goodResp = await goodAuth.close();
      expect(goodResp.statusCode, HttpStatus.ok);
      final cookie = goodResp.cookies.firstWhere((c) => c.name == 'omda_pin');
      await goodResp.drain<void>();

      final authedReq = await client.getUrl(Uri.parse('http://127.0.0.1:$port/manifest'));
      authedReq.headers.set('x-omda-session', sessionHeader);
      authedReq.cookies.add(cookie);
      final authedResp = await authedReq.close();
      expect(authedResp.statusCode, HttpStatus.ok);
      await authedResp.drain<void>();

      // Path traversal filename must be stripped to basename, and duplicate upload gets unique name
      for (final payload in ['first', 'second']) {
        final up = await client.postUrl(Uri.parse('http://127.0.0.1:$port/upload'));
        up.headers.set('x-omda-session', sessionHeader);
        up.cookies.add(cookie);
        up.headers.set('x-file-name', Uri.encodeComponent('../../evil.txt'));
        up.write(payload);
        final upResp = await up.close();
        expect(upResp.statusCode, HttpStatus.ok);
        await upResp.drain<void>();
      }

      expect(await File('${saveDir.path}/evil.txt').readAsString(), 'first');
      expect(await File('${saveDir.path}/evil (1).txt').readAsString(), 'second');
      expect(await File('${tempDir.path}/evil.txt').exists(), isFalse);
    } finally {
      await guarded.stop();
    }
  });

  test('WebTransferServer supports live updateSharedFiles from empty state and reports saved path in onUploadCompleted', () async {
    String? completedName;
    int? completedBytes;
    String? completedPath;

    final liveServer = WebTransferServer(
      port: 0,
      saveDirectory: saveDir.path,
      onUploadCompleted: (fileName, bytes, savedPath) {
        completedName = fileName;
        completedBytes = bytes;
        completedPath = savedPath;
      },
    );

    try {
      // Start with 0 files (two-way room ready for uploads & live host additions)
      await liveServer.start([]);
      final port = liveServer.activePort!;
      final sessionHeader = liveServer.sessionToken;

      final reqEmpty = await client.getUrl(Uri.parse('http://127.0.0.1:$port/manifest'));
      reqEmpty.headers.set('x-omda-session', sessionHeader);
      final respEmpty = await reqEmpty.close();
      expect(respEmpty.statusCode, HttpStatus.ok);
      expect(respEmpty.headers.value('cache-control'), contains('no-store'));
      final emptyJson = jsonDecode(await utf8.decoder.bind(respEmpty).join()) as Map<String, dynamic>;
      expect(emptyJson['count'], 0);

      // Host adds a file live while server is running
      final addedFile = File('${tempDir.path}/late_addition.txt')..writeAsStringSync('added live');
      liveServer.updateSharedFiles([
        FileMetadata(
          id: 'live1',
          name: 'late_addition.txt',
          size: await addedFile.length(),
          localAbsolutePath: addedFile.path,
        ),
      ]);

      final reqUpdated = await client.getUrl(Uri.parse('http://127.0.0.1:$port/manifest'));
      reqUpdated.headers.set('x-omda-session', sessionHeader);
      final respUpdated = await reqUpdated.close();
      expect(respUpdated.statusCode, HttpStatus.ok);
      final updatedJson = jsonDecode(await utf8.decoder.bind(respUpdated).join()) as Map<String, dynamic>;
      expect(updatedJson['count'], 1);
      final filesList = updatedJson['files'] as List<dynamic>;
      expect((filesList.first as Map<String, dynamic>)['name'], 'late_addition.txt');

      // Browser uploads a file back and onUploadCompleted receives exact path
      final upReq = await client.postUrl(Uri.parse('http://127.0.0.1:$port/upload'));
      upReq.headers.set('x-omda-session', sessionHeader);
      upReq.headers.set('x-file-name', Uri.encodeComponent('reply.bin'));
      upReq.add(utf8.encode('browser-upload-payload'));
      final upResp = await upReq.close();
      expect(upResp.statusCode, HttpStatus.ok);
      await upResp.drain<void>();

      expect(completedName, 'reply.bin');
      expect(completedBytes, utf8.encode('browser-upload-payload').length);
      expect(completedPath, isNotNull);
      expect(File(completedPath!).existsSync(), isTrue);
      expect(File(completedPath!).parent.path, saveDir.path);
    } finally {
      await liveServer.stop();
    }
  });
}
