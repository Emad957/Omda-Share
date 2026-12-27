import 'dart:math' as math;

/// Represents a point-in-time snapshot of transferred bytes.
class SpeedSample {
  final DateTime time;
  final int totalBytes;

  const SpeedSample(this.time, this.totalBytes);
}

/// Computes file transfer speed and estimated time of arrival (ETA)
/// using a sliding window of recent byte progress and exponential smoothing (EMA).
class SpeedCalculator {
  final Duration windowDuration;
  final double smoothingFactor; // Alpha for EMA (0 < alpha <= 1)

  final List<SpeedSample> _samples = [];
  double _smoothedSpeed = 0.0;
  int _lastTotalBytes = 0;

  SpeedCalculator({
    this.windowDuration = const Duration(milliseconds: 2000),
    this.smoothingFactor = 0.35,
  });

  /// Current smoothed transfer speed in bytes per second.
  double get currentSpeedBytesPerSec => _smoothedSpeed;

  /// Last recorded total bytes.
  int get lastTotalBytes => _lastTotalBytes;

  /// Resets the speed calculator history.
  void reset([int initialBytes = 0]) {
    _samples.clear();
    _smoothedSpeed = 0.0;
    _lastTotalBytes = initialBytes;
  }

  /// Records a new byte snapshot at the current or specified [time].
  void recordBytes(int totalBytes, [DateTime? time]) {
    final now = time ?? DateTime.now();
    if (_samples.isNotEmpty) {
      final counterRewound = totalBytes < _lastTotalBytes;
      final staleGap = now.difference(_samples.last.time) > windowDuration * 2;
      if (counterRewound || staleGap) {
        _samples.clear();
        _smoothedSpeed = 0.0;
      }
    }
    _lastTotalBytes = totalBytes;

    _samples.add(SpeedSample(now, totalBytes));

    // Prune samples older than the sliding window, keeping at least 2 samples if available
    final cutoff = now.subtract(windowDuration);
    while (_samples.length > 2 && _samples.first.time.isBefore(cutoff)) {
      _samples.removeAt(0);
    }

    _recalculateSpeed();
  }

  void _recalculateSpeed() {
    if (_samples.length < 2) return;

    final oldest = _samples.first;
    final newest = _samples.last;

    final elapsedMs = newest.time.difference(oldest.time).inMilliseconds;
    if (elapsedMs < 100) return; // Too short to produce stable rate

    final bytesDelta = newest.totalBytes - oldest.totalBytes;
    if (bytesDelta < 0) {
      _samples
        ..clear()
        ..add(newest);
      _smoothedSpeed = 0.0;
      return;
    }

    final rawSpeed = (bytesDelta / elapsedMs) * 1000.0;
    if (!rawSpeed.isFinite || rawSpeed < 0) return;

    if (!_smoothedSpeed.isFinite || _smoothedSpeed <= 0.0) {
      _smoothedSpeed = rawSpeed;
    } else {
      // Exponential Moving Average
      _smoothedSpeed = (smoothingFactor * rawSpeed) + ((1.0 - smoothingFactor) * _smoothedSpeed);
    }
  }

  /// Calculates estimated time remaining in seconds for the given [remainingBytes].
  int calculateEtaSeconds(int remainingBytes) {
    if (!_smoothedSpeed.isFinite || _smoothedSpeed <= 1024 || remainingBytes <= 0) {
      return 0;
    }
    final rawEta = remainingBytes / _smoothedSpeed;
    if (!rawEta.isFinite || rawEta <= 0) {
      return 0;
    }
    final eta = rawEta.ceil();
    return math.max(0, eta);
  }
}
