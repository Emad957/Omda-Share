import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import '../../core/constants.dart';
import '../../core/crypto_utils.dart';
import '../../core/logger.dart';
import '../../core/speed_calculator.dart';
import '../../domain/models/file_metadata.dart';
import '../../services/storage_service.dart';
import '../lan/network_interface_helper.dart';
import 'embedded_web_client.dart';

class WebTransferServer {
  final int port;
  final String saveDirectory;
  final String deviceName;

  HttpServer? _server;
  List<FileMetadata> _sharedFiles = [];
  bool _isRunning = false;

  int _activeTransferredBytes = 0;
  int _activeTotalBytes = 0;
  String _activeFileName = '';
  bool _isTransferActive = false;
  final SpeedCalculator _webSpeedCalculator = SpeedCalculator();

  /// Optional 4-digit PIN required to access files or upload via browser.
  String? accessPin;
  final Set<String> _authorizedTokens = {};

  /// When true, each server start generates a random `/s/<token>` path so
  /// devices on the same LAN cannot guess the root URL.
  final bool requireSessionToken;
  String _sessionToken = '';
  String get sessionToken => _sessionToken;

  /// Called when a browser attempts to upload a file and confirmation is enabled.
  final Future<bool> Function(String fileName, int bytes, String clientIp)?
      onUploadApprovalRequired;

  /// Called when a browser finishes uploading a file to this device.
  final void Function(String fileName, int bytes)? onUploadReceived;

  /// Called when a browser finishes uploading a file, including its saved path.
  final void Function(String fileName, int bytes, String savedPath)? onUploadCompleted;

  WebTransferServer({
    this.port = AppConstants.defaultWebSharePort,
    required this.saveDirectory,
    this.deviceName = 'OmdaShare',
    this.accessPin,
    this.requireSessionToken = true,
    this.onUploadApprovalRequired,
    this.onUploadReceived,
    this.onUploadCompleted,
  });

  static String _generateSessionToken({int length = 8}) {
    const chars = 'abcdefghjkmnpqrstuvwxyz23456789';
    final rng = Random.secure();
    return List.generate(length, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  bool _hasValidSessionToken(HttpRequest request) {
    if (!requireSessionToken || _sessionToken.isEmpty) return true;
    final headerToken = request.headers.value('x-omda-session')?.trim();
    if (headerToken == _sessionToken) return true;
    final queryToken = request.uri.queryParameters['token']?.trim();
    if (queryToken == _sessionToken) return true;
    for (final cookie in request.cookies) {
      if (cookie.name == 'omda_session' && cookie.value == _sessionToken) {
        return true;
      }
    }
    return false;
  }

  void setAccessPin(String? pin) {
    final trimmed = pin?.trim();
    accessPin = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    _authorizedTokens.clear();
  }

  bool get isPinRequired => accessPin != null && accessPin!.isNotEmpty;

  bool _isAuthorized(HttpRequest request) {
    if (!isPinRequired) return true;
    final headerPin = request.headers.value('x-omda-pin')?.trim();
    if (headerPin == accessPin) return true;
    final queryPin = request.uri.queryParameters['pin']?.trim();
    if (queryPin == accessPin) return true;
    for (final cookie in request.cookies) {
      if (cookie.name == 'omda_pin' && _authorizedTokens.contains(cookie.value)) {
        return true;
      }
    }
    return false;
  }

  bool get isRunning => _isRunning;
  int? get activePort => _server?.port;

  void updateSharedFiles(List<FileMetadata> files) {
    _sharedFiles = List.from(files);
    AppLogger.info('WebTransferServer updated shared files count: ${_sharedFiles.length}');
  }

  Future<void> start(List<FileMetadata> files) async {
    await stop();
    _sharedFiles = List.from(files);
    _sessionToken = requireSessionToken ? _generateSessionToken() : '';

    try {
      AppLogger.info('Binding WebTransferServer on 0.0.0.0:$port (saving uploads to $saveDirectory)...');
      _server = await HttpServer.bind(
        InternetAddress.anyIPv4,
        port,
        shared: true,
      );
      _isRunning = true;
      AppLogger.info('WebTransferServer successfully listening on 0.0.0.0:${_server!.port}');

      _server!.listen(
        _handleHttpRequest,
        onError: (err, st) {
          AppLogger.error('Web server socket error', err, st);
        },
        onDone: () {
          AppLogger.info('Web server listener closed');
        },
        cancelOnError: false,
      );
    } catch (e, st) {
      AppLogger.error('Failed to bind WebTransferServer on port $port', e, st);
      rethrow;
    }
  }

  Future<List<String>> getShareUrls() async {
    final ips = await NetworkInterfaceHelper.getLocalIPv4Addresses();
    final p = activePort ?? port;
    final suffix = (requireSessionToken && _sessionToken.isNotEmpty)
        ? '/s/$_sessionToken'
        : '';
    final urls = ips.map((ip) => 'http://$ip:$p$suffix').toList();
    AppLogger.info('WebTransferServer share URLs: $urls');
    return urls;
  }

  Future<void> stop() async {
    if (_server != null) {
      try {
        await _server!.close(force: true);
      } catch (e) {
        AppLogger.warning('Error stopping web server: $e');
      }
      _server = null;
      _isRunning = false;
      AppLogger.info('WebTransferServer stopped');
    }
  }

  Future<void> _handleHttpRequest(HttpRequest request) async {
    final clientIp = request.connectionInfo?.remoteAddress.address ?? 'unknown';
    final method = request.method;
    final path = request.uri.path;

    AppLogger.info('WebTransferServer Request: $method $path from $clientIp');

    // CORS headers
    request.response.headers.add('Access-Control-Allow-Origin', '*');
    request.response.headers.add('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
    request.response.headers.add('Access-Control-Allow-Headers', '*');

    if (method == 'OPTIONS') {
      request.response.statusCode = HttpStatus.ok;
      await request.response.close();
      return;
    }

    try {
      if (path == '/ping') {
        request.response.statusCode = HttpStatus.ok;
        request.response.write('pong');
        await request.response.close();
        return;
      }

      if (requireSessionToken &&
          _sessionToken.isNotEmpty &&
          (path == '/s/$_sessionToken' || path == '/s/$_sessionToken/')) {
        request.response.cookies.add(
          Cookie('omda_session', _sessionToken)
            ..httpOnly = true
            ..path = '/',
        );
        await _serveWebClient(request);
        return;
      }

      if (!_hasValidSessionToken(request)) {
        request.response.statusCode = HttpStatus.forbidden;
        request.response.headers.contentType = ContentType.text;
        request.response.write('Forbidden: invalid or missing session link');
        await request.response.close();
        return;
      }

      if (path == '/' || path == '/index.html') {
        await _serveWebClient(request);
      } else if (path == '/auth-status') {
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({
          'pinRequired': isPinRequired,
          'authorized': _isAuthorized(request),
        }));
        await request.response.close();
      } else if (path == '/auth' && method == 'POST') {
        await _handleAuth(request);
      } else if (!_isAuthorized(request)) {
        request.response.statusCode = HttpStatus.unauthorized;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({'error': 'PIN required'}));
        await request.response.close();
      } else if (path == '/manifest') {
        await _serveManifest(request);
      } else if (path.startsWith('/download/')) {
        final fileId = path.substring('/download/'.length);
        await _serveFileDownload(request, fileId);
      } else if (path == '/download-all-zip') {
        await _serveZipDownload(request);
      } else if (path == '/upload' && method == 'POST') {
        await _handleFileUpload(request);
      } else if (path == '/progress') {
        _webSpeedCalculator.recordBytes(_activeTransferredBytes);
        final speed = _webSpeedCalculator.currentSpeedBytesPerSec;
        final remaining = _activeTotalBytes > _activeTransferredBytes ? _activeTotalBytes - _activeTransferredBytes : 0;
        final eta = _webSpeedCalculator.calculateEtaSeconds(remaining);
        final progress = _activeTotalBytes > 0 ? (_activeTransferredBytes / _activeTotalBytes) : 0.0;

        final json = {
          'active': _isTransferActive,
          'fileName': _activeFileName,
          'transferredBytes': _activeTransferredBytes,
          'totalBytes': _activeTotalBytes,
          'progress': progress,
          'speedBytesPerSec': speed,
          'etaSeconds': eta,
        };
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(json));
        await request.response.close();
      } else {
        request.response.statusCode = HttpStatus.notFound;
        request.response.write('Not Found');
        await request.response.close();
      }
    } catch (e, st) {
      AppLogger.error('Error handling HTTP request $method $path from $clientIp', e, st);
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        request.response.write('Internal Error: $e');
        await request.response.close();
      } catch (err) {
        AppLogger.error('Failed to send error response to $clientIp: $err');
      }
    }
  }

  Future<void> _handleAuth(HttpRequest request) async {
    if (!isPinRequired) {
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'authorized': true}));
      await request.response.close();
      return;
    }

    try {
      final body = await utf8.decoder.bind(request).join();
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      final pin = (decoded['pin'] as String? ?? '').trim();
      if (pin != accessPin) {
        request.response.statusCode = HttpStatus.unauthorized;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({'authorized': false, 'error': 'Invalid PIN'}));
        await request.response.close();
        return;
      }

      final token = CryptoUtils.generateSessionToken(24);
      _authorizedTokens.add(token);
      final cookie = Cookie('omda_pin', token)
        ..httpOnly = true
        ..path = '/';
      request.response.cookies.add(cookie);
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'authorized': true}));
      await request.response.close();
    } catch (e) {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'authorized': false, 'error': 'Bad request'}));
      await request.response.close();
    }
  }

  Future<void> _serveWebClient(HttpRequest request) async {
    request.response.headers.contentType = ContentType.html;
    // The page is generated by the app, so a browser must never keep an old
    // copy: that is exactly how a redesigned screen still looked unchanged.
    request.response.headers.set('Cache-Control', 'no-store, must-revalidate');
    request.response.headers.set('Pragma', 'no-cache');
    request.response.headers.set('Expires', '0');
    request.response.write(kEmbeddedWebClientHtml);
    await request.response.close();
  }

  Future<void> _serveManifest(HttpRequest request) async {
    final json = {
      'deviceName': deviceName,
      'count': _sharedFiles.length,
      'files': _sharedFiles.map((f) => f.toJson()).toList(),
    };
    request.response.headers.contentType = ContentType.json;
    request.response.headers.set('Cache-Control', 'no-store, no-cache, must-revalidate');
    request.response.write(jsonEncode(json));
    await request.response.close();
  }

  Future<void> _serveFileDownload(HttpRequest request, String fileId) async {
    final fileMeta = _sharedFiles.firstWhere(
      (f) => f.id == fileId,
      orElse: () => throw Exception('File not found: $fileId'),
    );

    final localPath = fileMeta.localAbsolutePath;
    if (localPath == null || !await File(localPath).exists()) {
      AppLogger.error('Source file missing on disk for download: $localPath');
      request.response.statusCode = HttpStatus.notFound;
      request.response.write('Source file missing');
      await request.response.close();
      return;
    }

    final file = File(localPath);
    final totalLength = await file.length();
    AppLogger.info('Serving download for ${fileMeta.name} ($totalLength bytes) to ${request.connectionInfo?.remoteAddress.address}');

    // Support HTTP Range requests (206 Partial Content)
    final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
    int start = 0;
    int end = totalLength - 1;

    if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
      final parts = rangeHeader.substring(6).split('-');
      start = int.tryParse(parts[0]) ?? 0;
      if (parts.length > 1 && parts[1].isNotEmpty) {
        end = int.tryParse(parts[1]) ?? end;
      }
      request.response.statusCode = HttpStatus.partialContent;
      request.response.headers.add(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/$totalLength',
      );
    } else {
      request.response.statusCode = HttpStatus.ok;
    }

    final contentLength = (end - start) + 1;
    request.response.headers.contentLength = contentLength;
    request.response.headers.add(
      'content-disposition',
      'attachment; filename="${Uri.encodeComponent(fileMeta.name)}"',
    );
    request.response.headers.contentType = ContentType('application', 'octet-stream');

    _activeFileName = fileMeta.name;
    _activeTotalBytes = contentLength;
    _activeTransferredBytes = 0;
    _isTransferActive = true;
    _webSpeedCalculator.reset(0);

    final stream = file.openRead(start, end + 1).map((chunk) {
      _activeTransferredBytes += chunk.length;
      return chunk;
    });

    try {
      await request.response.addStream(stream);
      await request.response.close();
    } finally {
      _isTransferActive = false;
    }
    AppLogger.info('Finished download stream for ${fileMeta.name}');
  }

  Future<void> _serveZipDownload(HttpRequest request) async {
    if (_sharedFiles.isEmpty) {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write('No files to archive');
      await request.response.close();
      return;
    }

    AppLogger.info('Streaming ZIP download for ${_sharedFiles.length} files...');
    final tempZipPath = p.join(
      Directory.systemTemp.path,
      'omdashare_batch_${DateTime.now().millisecondsSinceEpoch}.zip',
    );
    final tempZipFile = File(tempZipPath);

    try {
      await _writeStoredZip(_sharedFiles, tempZipFile);

      final zipSize = await tempZipFile.length();
      request.response.headers.contentType = ContentType('application', 'zip');
      request.response.headers.contentLength = zipSize;
      request.response.headers.add(
        'content-disposition',
        'attachment; filename="OmdaShare_Batch.zip"',
      );
      await request.response.addStream(tempZipFile.openRead());
      await request.response.close();
      AppLogger.info('Finished streaming ZIP download response ($zipSize bytes)');
    } finally {
      try {
        if (await tempZipFile.exists()) {
          await tempZipFile.delete();
        }
      } catch (_) {}
    }
  }

  /// Writes a standard uncompressed (STORE) ZIP archive directly to [outFile]
  /// in bounded streaming chunks so multi-GB folders never buffer in RAM.
  Future<void> _writeStoredZip(List<FileMetadata> files, File outFile) async {
    final raf = await outFile.open(mode: FileMode.write);
    final entries = <({List<int> nameBytes, int crc, int size, int offset})>[];
    int offset = 0;

    try {
      for (final fileMeta in files) {
        final filePath = fileMeta.localAbsolutePath;
        if (filePath == null) continue;
        final srcFile = File(filePath);
        if (!await srcFile.exists()) continue;

        final rawName = fileMeta.relativePath.isNotEmpty
            ? fileMeta.relativePath
            : fileMeta.name;
        final entryName = rawName.replaceAll('\\', '/');
        final nameBytes = utf8.encode(entryName);

        final localHeaderOffset = offset;
        final localHeader = ByteData(30)
          ..setUint32(0, 0x04034b50, Endian.little)
          ..setUint16(4, 20, Endian.little)
          ..setUint16(6, 0x0800, Endian.little) // UTF-8 filename flag
          ..setUint16(8, 0, Endian.little) // compression: STORE (0)
          ..setUint16(10, 0, Endian.little)
          ..setUint16(12, 0x5421, Endian.little)
          ..setUint32(14, 0, Endian.little)
          ..setUint32(18, 0, Endian.little)
          ..setUint32(22, 0, Endian.little)
          ..setUint16(26, nameBytes.length, Endian.little)
          ..setUint16(28, 0, Endian.little);

        await raf.writeFrom(localHeader.buffer.asUint8List());
        await raf.writeFrom(nameBytes);
        offset += 30 + nameBytes.length;

        int crc = 0;
        int size = 0;
        await for (final chunk in srcFile.openRead()) {
          crc = getCrc32(chunk, crc);
          size += chunk.length;
          await raf.writeFrom(chunk);
        }
        offset += size;

        // Patch CRC-32 and uncompressed/compressed sizes into the local header.
        final patch = ByteData(12)
          ..setUint32(0, crc & 0xFFFFFFFF, Endian.little)
          ..setUint32(4, size, Endian.little)
          ..setUint32(8, size, Endian.little);
        await raf.setPosition(localHeaderOffset + 14);
        await raf.writeFrom(patch.buffer.asUint8List());
        await raf.setPosition(offset);

        entries.add((
          nameBytes: nameBytes,
          crc: crc & 0xFFFFFFFF,
          size: size,
          offset: localHeaderOffset,
        ));
      }

      final cdOffset = offset;
      int cdSize = 0;
      for (final e in entries) {
        final cdHeader = ByteData(46)
          ..setUint32(0, 0x02014b50, Endian.little)
          ..setUint16(4, 20, Endian.little)
          ..setUint16(6, 20, Endian.little)
          ..setUint16(8, 0x0800, Endian.little)
          ..setUint16(10, 0, Endian.little)
          ..setUint16(12, 0, Endian.little)
          ..setUint16(14, 0x5421, Endian.little)
          ..setUint32(16, e.crc, Endian.little)
          ..setUint32(20, e.size, Endian.little)
          ..setUint32(24, e.size, Endian.little)
          ..setUint16(28, e.nameBytes.length, Endian.little)
          ..setUint16(30, 0, Endian.little)
          ..setUint16(32, 0, Endian.little)
          ..setUint16(34, 0, Endian.little)
          ..setUint16(36, 0, Endian.little)
          ..setUint32(38, 0, Endian.little)
          ..setUint32(42, e.offset, Endian.little);
        await raf.writeFrom(cdHeader.buffer.asUint8List());
        await raf.writeFrom(e.nameBytes);
        cdSize += 46 + e.nameBytes.length;
      }

      final eocd = ByteData(22)
        ..setUint32(0, 0x06054b50, Endian.little)
        ..setUint16(4, 0, Endian.little)
        ..setUint16(6, 0, Endian.little)
        ..setUint16(8, entries.length, Endian.little)
        ..setUint16(10, entries.length, Endian.little)
        ..setUint32(12, cdSize, Endian.little)
        ..setUint32(16, cdOffset, Endian.little)
        ..setUint16(20, 0, Endian.little);
      await raf.writeFrom(eocd.buffer.asUint8List());
    } finally {
      await raf.close();
    }
  }

  String _sanitizeUploadFilename(String rawName) {
    final normalized = rawName.replaceAll('\\', '/').trim();
    var base = p.basename(normalized);
    // Strip control characters and disallowed Windows filename characters
    base = base.replaceAll(RegExp(r'[\x00-\x1F<>:"/\\|?*]'), '_').trim();
    if (base.isEmpty || base == '.' || base == '..') {
      return 'uploaded_${DateTime.now().millisecondsSinceEpoch}.dat';
    }
    return base;
  }

  Future<void> _handleFileUpload(HttpRequest request) async {
    final clientIp = request.connectionInfo?.remoteAddress.address ?? 'unknown';
    final dir = Directory(saveDirectory);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    // Determine and sanitize target file name (prevent path traversal)
    String rawName = request.headers.value('x-file-name') ?? '';
    if (rawName.isNotEmpty) {
      try {
        rawName = Uri.decodeComponent(rawName);
      } catch (_) {}
    }

    final fileName = _sanitizeUploadFilename(rawName);
    final totalLen = request.headers.contentLength;

    if (onUploadApprovalRequired != null) {
      final approved = await onUploadApprovalRequired!(
        fileName,
        totalLen > 0 ? totalLen : 0,
        clientIp,
      );
      if (!approved) {
        await request.drain<void>();
        request.response.statusCode = HttpStatus.forbidden;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({'status': 'declined'}));
        await request.response.close();
        return;
      }
    }

    final uniquePath = await StorageService.getUniqueFilePath(saveDirectory, fileName);
    final targetFile = File(uniquePath);
    AppLogger.info('Receiving web upload: $fileName to ${targetFile.path} from $clientIp...');

    _activeFileName = fileName;
    _activeTotalBytes = totalLen > 0 ? totalLen : 0;
    _activeTransferredBytes = 0;
    _isTransferActive = true;
    _webSpeedCalculator.reset(0);

    final sink = targetFile.openWrite();
    int receivedBytes = 0;

    try {
      await for (final chunk in request) {
        receivedBytes += chunk.length;
        _activeTransferredBytes = receivedBytes;
        sink.add(chunk);
      }
      await sink.flush();
    } catch (e) {
      await sink.close();
      try {
        if (await targetFile.exists()) await targetFile.delete();
      } catch (_) {}
      _isTransferActive = false;
      rethrow;
    }
    await sink.close();
    _isTransferActive = false;

    AppLogger.info('Web upload completed: ${p.basename(uniquePath)} ($receivedBytes bytes) from $clientIp');
    try {
      onUploadReceived?.call(p.basename(uniquePath), receivedBytes);
      onUploadCompleted?.call(p.basename(uniquePath), receivedBytes, uniquePath);
    } catch (_) {}
    request.response.statusCode = HttpStatus.ok;
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode({
      'status': 'ok',
      'file': p.basename(uniquePath),
      'bytes': receivedBytes,
    }));
    await request.response.close();
  }
}
