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
import '../lan/network_interface_helper.dart';
import 'embedded_web_client.dart';

class WebTransferProgress {
  final bool active;
  final String fileName;
  final int transferredBytes;
  final int totalBytes;
  final double speedBytesPerSec;
  final bool isUpload;

  const WebTransferProgress({
    required this.active,
    this.fileName = '',
    this.transferredBytes = 0,
    this.totalBytes = 0,
    this.speedBytesPerSec = 0,
    this.isUpload = false,
  });

  double get progress =>
      totalBytes > 0 ? (transferredBytes / totalBytes).clamp(0.0, 1.0) : 0.0;
}

class _ActiveWebTransfer {
  final String fileName;
  int transferredBytes;
  int totalBytes;
  final bool isUpload;

  _ActiveWebTransfer({
    required this.fileName,
    required this.totalBytes,
    required this.isUpload,
  }) : transferredBytes = 0;
}

class WebTransferServer {
  final int port;
  final String saveDirectory;
  final String deviceName;

  HttpServer? _server;
  List<FileMetadata> _sharedFiles = [];
  bool _isRunning = false;

  int _nextTransferId = 1;
  final Map<int, _ActiveWebTransfer> _activeTransfers = {};
  final Set<String> _reservedUploadPaths = {};
  final Map<String, ({int failures, DateTime blockedUntil})> _authAttempts = {};
  DateTime _lastProgressEmit = DateTime.fromMillisecondsSinceEpoch(0);
  final SpeedCalculator _webSpeedCalculator = SpeedCalculator();
  final StreamController<WebTransferProgress> _progressController =
      StreamController<WebTransferProgress>.broadcast();

  Stream<WebTransferProgress> get progressStream => _progressController.stream;

  WebTransferProgress _aggregateProgress() {
    if (_activeTransfers.isEmpty) {
      return const WebTransferProgress(active: false);
    }
    int transferred = 0;
    int total = 0;
    bool anyUpload = false;
    for (final entry in _activeTransfers.values) {
      transferred += entry.transferredBytes;
      total += entry.totalBytes;
      if (entry.isUpload) anyUpload = true;
    }
    final first = _activeTransfers.values.first;
    final label = _activeTransfers.length == 1
        ? first.fileName
        : '${first.fileName} (+${_activeTransfers.length - 1})';
    _webSpeedCalculator.recordBytes(transferred);
    return WebTransferProgress(
      active: true,
      fileName: label,
      transferredBytes: transferred,
      totalBytes: total,
      speedBytesPerSec: _webSpeedCalculator.currentSpeedBytesPerSec,
      isUpload: anyUpload,
    );
  }

  int _beginTransfer({
    required String fileName,
    required int totalBytes,
    required bool isUpload,
  }) {
    final id = _nextTransferId++;
    final wasEmpty = _activeTransfers.isEmpty;
    _activeTransfers[id] = _ActiveWebTransfer(
      fileName: fileName,
      totalBytes: totalBytes > 0 ? totalBytes : 0,
      isUpload: isUpload,
    );
    if (wasEmpty) {
      _webSpeedCalculator.reset(0);
    }
    _emitProgress(force: true);
    return id;
  }

  void _endTransfer(int id) {
    _activeTransfers.remove(id);
    if (_activeTransfers.isEmpty) {
      _webSpeedCalculator.reset(0);
    }
    _emitProgress(force: true);
  }

  void _emitProgress({bool force = false}) {
    if (_progressController.isClosed) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastProgressEmit) < const Duration(milliseconds: 220)) {
      return;
    }
    _lastProgressEmit = now;
    _progressController.add(_aggregateProgress());
  }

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
    final maskedUrls = ips
        .map((ip) => 'http://$ip:$p${(requireSessionToken && _sessionToken.isNotEmpty) ? '/s/****' : ''}')
        .toList();
    AppLogger.info('WebTransferServer share URLs: $maskedUrls');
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
      _activeTransfers.clear();
      _reservedUploadPaths.clear();
      _authAttempts.clear();
      _authorizedTokens.clear();
      _webSpeedCalculator.reset(0);
      _emitProgress(force: true);
      AppLogger.info('WebTransferServer stopped');
    }
  }

  Future<void> dispose() async {
    await stop();
    if (!_progressController.isClosed) {
      await _progressController.close();
    }
  }

  Future<void> _handleHttpRequest(HttpRequest request) async {
    final clientIp = request.connectionInfo?.remoteAddress.address ?? 'unknown';
    final method = request.method;
    final path = request.uri.path;

    final logPath = path.startsWith('/s/') ? '/s/****' : path;
    AppLogger.info('WebTransferServer Request: $method $logPath from $clientIp');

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
        final queryToken = request.uri.queryParameters['token']?.trim();
        if (requireSessionToken &&
            _sessionToken.isNotEmpty &&
            queryToken == _sessionToken) {
          request.response.cookies.add(
            Cookie('omda_session', _sessionToken)
              ..httpOnly = true
              ..path = '/',
          );
        }
        await _serveWebClient(request);
      } else if (path == '/auth-status') {
        request.response.headers.contentType = ContentType.json;
        request.response.headers.set('Cache-Control', 'no-store, no-cache, must-revalidate');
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
        final rawId = path.substring('/download/'.length);
        final String fileId;
        try {
          fileId = Uri.decodeComponent(rawId);
        } on FormatException {
          request.response.statusCode = HttpStatus.badRequest;
          request.response.write('Invalid file ID encoding');
          await request.response.close();
          return;
        } on ArgumentError {
          request.response.statusCode = HttpStatus.badRequest;
          request.response.write('Invalid file ID encoding');
          await request.response.close();
          return;
        }
        await _serveFileDownload(request, fileId);
      } else if (path == '/download-all-zip') {
        await _serveZipDownload(request);
      } else if (path == '/upload' && method == 'POST') {
        await _handleFileUpload(request);
      } else if (path == '/progress') {
        final agg = _aggregateProgress();
        final remaining = agg.totalBytes > agg.transferredBytes
            ? agg.totalBytes - agg.transferredBytes
            : 0;
        final eta = _webSpeedCalculator.calculateEtaSeconds(remaining);

        final json = {
          'active': agg.active,
          'fileName': agg.fileName,
          'transferredBytes': agg.transferredBytes,
          'totalBytes': agg.totalBytes,
          'progress': agg.progress,
          'speedBytesPerSec': agg.speedBytesPerSec,
          'etaSeconds': eta,
        };
        request.response.headers.contentType = ContentType.json;
        request.response.headers.set('Cache-Control', 'no-store, no-cache, must-revalidate');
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

    final clientIp = request.connectionInfo?.remoteAddress.address ?? 'unknown';
    final now = DateTime.now();
    final attempt = _authAttempts[clientIp];
    if (attempt != null && now.isBefore(attempt.blockedUntil)) {
      final retryAfter = max(1, attempt.blockedUntil.difference(now).inSeconds);
      request.response.statusCode = HttpStatus.tooManyRequests;
      request.response.headers.set(HttpHeaders.retryAfterHeader, retryAfter.toString());
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'authorized': false,
        'error': 'Too many attempts. Try again later.',
      }));
      await request.response.close();
      return;
    }

    const maxAuthBodyBytes = 1024;
    if (request.headers.contentLength > maxAuthBodyBytes) {
      request.response.persistentConnection = false;
      request.response.statusCode = HttpStatus.requestEntityTooLarge;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'authorized': false, 'error': 'Payload too large'}));
      await request.response.close();
      return;
    }

    try {
      final builder = BytesBuilder(copy: false);
      int totalBytes = 0;
      await for (final chunk in request) {
        totalBytes += chunk.length;
        if (totalBytes > maxAuthBodyBytes) {
          request.response.persistentConnection = false;
          request.response.statusCode = HttpStatus.requestEntityTooLarge;
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode({'authorized': false, 'error': 'Payload too large'}));
          await request.response.close();
          return;
        }
        builder.add(chunk);
      }

      final body = utf8.decode(builder.takeBytes());
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Expected JSON object');
      }
      final pin = (decoded['pin'] as String? ?? '').trim();
      if (pin != accessPin) {
        final failures = (attempt?.failures ?? 0) + 1;
        final backoffSec = failures < 5
            ? 0
            : min(300, 5 * (1 << min(6, failures - 5)));
        _authAttempts[clientIp] = (
          failures: failures,
          blockedUntil: DateTime.now().add(Duration(seconds: backoffSec)),
        );
        request.response.statusCode = HttpStatus.unauthorized;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({'authorized': false, 'error': 'Invalid PIN'}));
        await request.response.close();
        return;
      }

      _authAttempts.remove(clientIp);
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

  String _buildContentDisposition(String fileName) {
    final asciiFallback = fileName
        .replaceAll(RegExp(r'[^\x20-\x7E]'), '_')
        .replaceAll(RegExp(r'["\\;]'), '_')
        .trim();
    final safeFallback = asciiFallback.isEmpty ? 'download' : asciiFallback;
    final encoded = Uri.encodeComponent(fileName);
    return "attachment; filename=\"$safeFallback\"; filename*=UTF-8''$encoded";
  }

  Future<void> _serveFileDownload(HttpRequest request, String fileId) async {
    final matches = _sharedFiles.where((f) => f.id == fileId);
    if (matches.isEmpty) {
      request.response.statusCode = HttpStatus.notFound;
      request.response.write('File not found');
      await request.response.close();
      return;
    }
    final fileMeta = matches.first;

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

    request.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    request.response.headers.add(
      'content-disposition',
      _buildContentDisposition(fileMeta.name),
    );
    request.response.headers.contentType = ContentType('application', 'octet-stream');

    // Support HTTP Range requests (206 Partial Content) with strict bounds checks
    final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
    int start = 0;
    int end = totalLength - 1;

    if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
      if (totalLength == 0) {
        request.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        request.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */0');
        await request.response.close();
        return;
      }
      final spec = rangeHeader.substring(6).split(',').first.trim();
      final parts = spec.split('-');
      final rawStart = parts.isNotEmpty ? parts[0].trim() : '';
      final rawEnd = parts.length > 1 ? parts[1].trim() : '';
      if (rawStart.isEmpty && rawEnd.isNotEmpty) {
        final suffixLen = int.tryParse(rawEnd);
        if (suffixLen == null || suffixLen <= 0) {
          request.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          request.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$totalLength');
          await request.response.close();
          return;
        }
        start = max(0, totalLength - suffixLen);
        end = totalLength - 1;
      } else {
        final parsedStart = int.tryParse(rawStart);
        final parsedEnd = rawEnd.isNotEmpty ? int.tryParse(rawEnd) : end;
        if (parsedStart == null ||
            parsedEnd == null ||
            parsedStart < 0 ||
            parsedStart >= totalLength ||
            parsedEnd < parsedStart) {
          request.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          request.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$totalLength');
          await request.response.close();
          return;
        }
        start = parsedStart;
        end = min(parsedEnd, totalLength - 1);
      }
      request.response.statusCode = HttpStatus.partialContent;
      request.response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/$totalLength',
      );
    } else {
      request.response.statusCode = HttpStatus.ok;
    }

    final contentLength = totalLength == 0 ? 0 : (end - start) + 1;
    request.response.headers.contentLength = contentLength;

    if (totalLength == 0) {
      await request.response.close();
      return;
    }

    final transferId = _beginTransfer(
      fileName: fileMeta.name,
      totalBytes: contentLength,
      isUpload: false,
    );
    final transfer = _activeTransfers[transferId]!;

    final stream = _readFileRangeChunked(file, start, end + 1).map((chunk) {
      transfer.transferredBytes += chunk.length;
      _emitProgress();
      return chunk;
    });

    try {
      await request.response.addStream(stream);
      await request.response.close();
      AppLogger.info('Finished download stream for ${fileMeta.name}');
    } catch (e) {
      AppLogger.warning('Download stream aborted for ${fileMeta.name}: $e');
      try {
        await request.response.close();
      } catch (_) {}
    } finally {
      _endTransfer(transferId);
    }
  }

  /// Reads [file] in 256 KB blocks to cut Dart event-loop overhead on large videos.
  Stream<List<int>> _readFileRangeChunked(
    File file,
    int start,
    int endExclusive, {
    int blockSize = 256 * 1024,
  }) async* {
    final raf = await file.open(mode: FileMode.read);
    try {
      await raf.setPosition(start);
      int pos = start;
      while (pos < endExclusive) {
        final toRead = min(blockSize, endExclusive - pos);
        final chunk = await raf.read(toRead);
        if (chunk.isEmpty) break;
        pos += chunk.length;
        yield chunk;
      }
    } finally {
      await raf.close();
    }
  }

  Future<void> _serveZipDownload(HttpRequest request) async {
    final accessible = <({FileMetadata meta, File file})>[];
    for (final meta in _sharedFiles) {
      final path = meta.localAbsolutePath;
      if (path == null) continue;
      final file = File(path);
      if (await file.exists()) {
        accessible.add((meta: meta, file: file));
      }
    }

    if (accessible.isEmpty) {
      request.response.statusCode = HttpStatus.notFound;
      request.response.write('No accessible files to archive');
      await request.response.close();
      return;
    }

    AppLogger.info('Live-streaming ZIP download for ${accessible.length} files...');
    int totalZipPayload = 0;
    for (final item in accessible) {
      try {
        totalZipPayload += await item.file.length();
      } catch (_) {}
    }
    final transferId = _beginTransfer(
      fileName: 'OmdaShare_Batch.zip',
      totalBytes: totalZipPayload,
      isUpload: false,
    );

    request.response.statusCode = HttpStatus.ok;
    request.response.headers.contentType = ContentType('application', 'zip');
    request.response.headers.add(
      'content-disposition',
      'attachment; filename="OmdaShare_Batch.zip"',
    );

    try {
      await request.response.addStream(
        _streamStoredZip(accessible, transferId: transferId),
      );
      await request.response.close();
      AppLogger.info('Finished live-streaming ZIP download response');
    } catch (e) {
      AppLogger.warning('ZIP download aborted by client: $e');
      try {
        await request.response.close();
      } catch (_) {}
    } finally {
      _endTransfer(transferId);
    }
  }

  String _sanitizeZipEntryPath(String rawName, Set<String> usedLower) {
    final normalized = rawName.replaceAll('\\', '/');
    final segments = normalized
        .split('/')
        .map((s) => s.replaceAll(RegExp(r'[\x00-\x1F:*?"<>|]'), '_').trim())
        .where((s) => s.isNotEmpty && s != '.' && s != '..')
        .toList();
    if (segments.isEmpty) {
      segments.add('file');
    }
    var candidate = segments.join('/');
    if (!usedLower.add(candidate.toLowerCase())) {
      final dirPart = segments.length > 1
          ? '${segments.sublist(0, segments.length - 1).join('/')}/'
          : '';
      final last = segments.last;
      final dot = last.lastIndexOf('.');
      final hasExt = dot > 0;
      final stem = hasExt ? last.substring(0, dot) : last;
      final ext = hasExt ? last.substring(dot) : '';
      var n = 1;
      while (true) {
        final next = '$dirPart$stem ($n)$ext';
        if (usedLower.add(next.toLowerCase())) {
          candidate = next;
          break;
        }
        n++;
      }
    }
    return candidate;
  }

  /// Streams a PKZIP uncompressed (STORE) archive with UTF-8 data descriptors
  /// directly over HTTP, upgrading seamlessly to Zip64 when any file, offset,
  /// central directory, or entry count exceeds 32-bit/16-bit PKZIP limits.
  Stream<List<int>> _streamStoredZip(
    List<({FileMetadata meta, File file})> files, {
    int? transferId,
  }) async* {
    const zip32Max = 0xFFFFFFFF;
    const zip16Max = 0xFFFF;
    final usedLower = <String>{};
    final transfer = transferId != null ? _activeTransfers[transferId] : null;
    final entries = <({
      List<int> nameBytes,
      int crc,
      int size,
      int offset,
      bool localZip64,
    })>[];
    int offset = 0;
    bool archiveUsesZip64 = false;

    for (final item in files) {
      final rawName = item.meta.relativePath.isNotEmpty
          ? item.meta.relativePath
          : item.meta.name;
      final entryName = _sanitizeZipEntryPath(rawName, usedLower);
      final nameBytes = utf8.encode(entryName);

      final fileLen = await item.file.length();
      final localZip64 = fileLen >= zip32Max;
      if (localZip64) archiveUsesZip64 = true;

      final localHeaderOffset = offset;
      final localExtra = localZip64
          ? (ByteData(20)
            ..setUint16(0, 0x0001, Endian.little)
            ..setUint16(2, 16, Endian.little)
            ..setUint64(4, 0, Endian.little)
            ..setUint64(12, 0, Endian.little))
          : null;
      final localHeader = ByteData(30)
        ..setUint32(0, 0x04034b50, Endian.little)
        ..setUint16(4, localZip64 ? 45 : 20, Endian.little)
        ..setUint16(6, 0x0808, Endian.little) // UTF-8 + data descriptor
        ..setUint16(8, 0, Endian.little) // compression: STORE (0)
        ..setUint16(10, 0, Endian.little)
        ..setUint16(12, 0x5421, Endian.little)
        ..setUint32(14, 0, Endian.little)
        ..setUint32(18, 0, Endian.little)
        ..setUint32(22, 0, Endian.little)
        ..setUint16(26, nameBytes.length, Endian.little)
        ..setUint16(28, localExtra?.lengthInBytes ?? 0, Endian.little);

      yield localHeader.buffer.asUint8List();
      yield nameBytes;
      offset += 30 + nameBytes.length;
      if (localExtra != null) {
        yield localExtra.buffer.asUint8List();
        offset += localExtra.lengthInBytes;
      }

      int crc = 0;
      int size = 0;
      await for (final chunk in _readFileRangeChunked(item.file, 0, fileLen)) {
        crc = getCrc32(chunk, crc);
        size += chunk.length;
        if (transfer != null) {
          transfer.transferredBytes += chunk.length;
          _emitProgress();
        }
        yield chunk;
      }
      offset += size;

      if (localZip64) {
        final descriptor = ByteData(24)
          ..setUint32(0, 0x08074b50, Endian.little)
          ..setUint32(4, crc & 0xFFFFFFFF, Endian.little)
          ..setUint64(8, size, Endian.little)
          ..setUint64(16, size, Endian.little);
        yield descriptor.buffer.asUint8List();
        offset += 24;
      } else {
        final descriptor = ByteData(16)
          ..setUint32(0, 0x08074b50, Endian.little)
          ..setUint32(4, crc & 0xFFFFFFFF, Endian.little)
          ..setUint32(8, size, Endian.little)
          ..setUint32(12, size, Endian.little);
        yield descriptor.buffer.asUint8List();
        offset += 16;
      }

      entries.add((
        nameBytes: nameBytes,
        crc: crc & 0xFFFFFFFF,
        size: size,
        offset: localHeaderOffset,
        localZip64: localZip64,
      ));
    }

    final cdOffset = offset;
    int cdSize = 0;
    for (final e in entries) {
      final needsZip64Size = e.size >= zip32Max;
      final needsZip64Offset = e.offset >= zip32Max;
      final entryZip64 = e.localZip64 || needsZip64Size || needsZip64Offset;
      if (entryZip64) archiveUsesZip64 = true;

      Uint8List? cdExtra;
      if (needsZip64Size || needsZip64Offset) {
        final dataLen = (needsZip64Size ? 16 : 0) + (needsZip64Offset ? 8 : 0);
        final bd = ByteData(4 + dataLen);
        bd.setUint16(0, 0x0001, Endian.little);
        bd.setUint16(2, dataLen, Endian.little);
        var pos = 4;
        if (needsZip64Size) {
          bd.setUint64(pos, e.size, Endian.little);
          pos += 8;
          bd.setUint64(pos, e.size, Endian.little);
          pos += 8;
        }
        if (needsZip64Offset) {
          bd.setUint64(pos, e.offset, Endian.little);
        }
        cdExtra = bd.buffer.asUint8List();
      }

      final cdHeader = ByteData(46)
        ..setUint32(0, 0x02014b50, Endian.little)
        ..setUint16(4, entryZip64 ? 45 : 20, Endian.little)
        ..setUint16(6, entryZip64 ? 45 : 20, Endian.little)
        ..setUint16(8, 0x0808, Endian.little)
        ..setUint16(10, 0, Endian.little)
        ..setUint16(12, 0, Endian.little)
        ..setUint16(14, 0x5421, Endian.little)
        ..setUint32(16, e.crc, Endian.little)
        ..setUint32(20, needsZip64Size ? zip32Max : e.size, Endian.little)
        ..setUint32(24, needsZip64Size ? zip32Max : e.size, Endian.little)
        ..setUint16(28, e.nameBytes.length, Endian.little)
        ..setUint16(30, cdExtra?.length ?? 0, Endian.little)
        ..setUint16(32, 0, Endian.little)
        ..setUint16(34, 0, Endian.little)
        ..setUint16(36, 0, Endian.little)
        ..setUint32(38, 0, Endian.little)
        ..setUint32(42, needsZip64Offset ? zip32Max : e.offset, Endian.little);
      yield cdHeader.buffer.asUint8List();
      yield e.nameBytes;
      cdSize += 46 + e.nameBytes.length;
      if (cdExtra != null) {
        yield cdExtra;
        cdSize += cdExtra.length;
      }
    }

    final needsZip64Eocd = archiveUsesZip64 ||
        entries.length >= zip16Max ||
        cdSize >= zip32Max ||
        cdOffset >= zip32Max;

    if (needsZip64Eocd) {
      final zip64EocdOffset = cdOffset + cdSize;
      final zip64Eocd = ByteData(56)
        ..setUint32(0, 0x06064b50, Endian.little)
        ..setUint64(4, 44, Endian.little)
        ..setUint16(12, 45, Endian.little)
        ..setUint16(14, 45, Endian.little)
        ..setUint32(16, 0, Endian.little)
        ..setUint32(20, 0, Endian.little)
        ..setUint64(24, entries.length, Endian.little)
        ..setUint64(32, entries.length, Endian.little)
        ..setUint64(40, cdSize, Endian.little)
        ..setUint64(48, cdOffset, Endian.little);
      yield zip64Eocd.buffer.asUint8List();

      final zip64Locator = ByteData(20)
        ..setUint32(0, 0x07064b50, Endian.little)
        ..setUint32(4, 0, Endian.little)
        ..setUint64(8, zip64EocdOffset, Endian.little)
        ..setUint32(16, 1, Endian.little);
      yield zip64Locator.buffer.asUint8List();
    }

    final eocd = ByteData(22)
      ..setUint32(0, 0x06054b50, Endian.little)
      ..setUint16(4, 0, Endian.little)
      ..setUint16(6, 0, Endian.little)
      ..setUint16(8, entries.length >= zip16Max ? zip16Max : entries.length, Endian.little)
      ..setUint16(10, entries.length >= zip16Max ? zip16Max : entries.length, Endian.little)
      ..setUint32(12, cdSize >= zip32Max ? zip32Max : cdSize, Endian.little)
      ..setUint32(16, cdOffset >= zip32Max ? zip32Max : cdOffset, Endian.little)
      ..setUint16(20, 0, Endian.little);
    yield eocd.buffer.asUint8List();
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

  /// Synchronously reserves a unique upload path inside [saveDirectory] so
  /// concurrent uploads with identical filenames never collide (TOCTOU fix).
  String _reserveUniqueUploadPath(String fileName) {
    final dot = fileName.lastIndexOf('.');
    final hasExt = dot > 0;
    final baseName = hasExt ? fileName.substring(0, dot) : fileName;
    final ext = hasExt ? fileName.substring(dot) : '';

    var candidate = p.join(saveDirectory, fileName);
    var counter = 1;
    while (_reservedUploadPaths.contains(candidate) ||
        File(candidate).existsSync()) {
      candidate = p.join(saveDirectory, '$baseName ($counter)$ext');
      counter++;
    }
    _reservedUploadPaths.add(candidate);
    return candidate;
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
        // Close the connection without draining potentially multi-GB bodies.
        request.response.persistentConnection = false;
        request.response.statusCode = HttpStatus.forbidden;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({'status': 'declined'}));
        await request.response.close();
        return;
      }
    }

    final uniquePath = _reserveUniqueUploadPath(fileName);
    final targetFile = File(uniquePath);
    AppLogger.info('Receiving web upload: $fileName to ${targetFile.path} from $clientIp...');

    final transferId = _beginTransfer(
      fileName: fileName,
      totalBytes: totalLen > 0 ? totalLen : 0,
      isUpload: true,
    );
    final transfer = _activeTransfers[transferId]!;

    IOSink? sink;
    int receivedBytes = 0;
    int unflushedBytes = 0;
    const flushIntervalBytes = 4 * 1024 * 1024;
    bool uploadFailed = false;

    try {
      sink = targetFile.openWrite();
      await for (final chunk in request) {
        receivedBytes += chunk.length;
        unflushedBytes += chunk.length;
        transfer.transferredBytes = receivedBytes;
        if (totalLen <= 0 && receivedBytes > transfer.totalBytes) {
          transfer.totalBytes = receivedBytes;
        }
        _emitProgress();
        sink.add(chunk);
        if (unflushedBytes >= flushIntervalBytes) {
          unflushedBytes = 0;
          await sink.flush();
        }
      }
      await sink.flush();
    } catch (e) {
      uploadFailed = true;
      rethrow;
    } finally {
      if (sink != null) {
        try {
          await sink.close();
        } catch (closeErr) {
          uploadFailed = true;
          AppLogger.warning('Error closing upload sink for $uniquePath: $closeErr');
        }
      }
      if (uploadFailed) {
        try {
          if (await targetFile.exists()) await targetFile.delete();
        } catch (_) {}
      }
      _reservedUploadPaths.remove(uniquePath);
      _endTransfer(transferId);
    }

    if (totalLen > 0 && receivedBytes < totalLen) {
      try {
        if (await targetFile.exists()) await targetFile.delete();
      } catch (_) {}
      request.response.statusCode = HttpStatus.badRequest;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'status': 'incomplete',
        'expected': totalLen,
        'received': receivedBytes,
      }));
      await request.response.close();
      return;
    }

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
