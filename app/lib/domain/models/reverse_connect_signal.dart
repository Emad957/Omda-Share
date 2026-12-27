import '../../core/constants.dart';
import 'device_info.dart';

class ReverseConnectSignal {
  final String targetDeviceId;
  final String sessionId;
  final DeviceInfo senderDevice;
  final List<String> senderIps;
  final int senderPort;
  final bool isPing;

  ReverseConnectSignal({
    required this.targetDeviceId,
    required this.sessionId,
    required this.senderDevice,
    required this.senderIps,
    this.senderPort = AppConstants.defaultTransferPort,
    this.isPing = false,
  });

  Map<String, dynamic> toJson() => {
    'targetDeviceId': targetDeviceId,
    'sessionId': sessionId,
    'senderDevice': senderDevice.toJson(),
    'senderIps': senderIps,
    'senderPort': senderPort,
    'isPing': isPing,
  };

  factory ReverseConnectSignal.fromJson(Map<String, dynamic> json) {
    final rawSender = json['senderDevice'];
    if (rawSender is! Map<String, dynamic>) {
      throw const FormatException(
        'Invalid ReverseConnectSignal: senderDevice must be a JSON object',
      );
    }
    final rawPort = (json['senderPort'] as num?)?.toInt();
    final port = (rawPort != null && rawPort >= 1 && rawPort <= 65535)
        ? rawPort
        : AppConstants.defaultTransferPort;
    return ReverseConnectSignal(
      targetDeviceId: json['targetDeviceId'] as String? ?? '',
      sessionId: json['sessionId'] as String? ?? '',
      senderDevice: DeviceInfo.fromJson(rawSender),
      senderIps: (json['senderIps'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
      senderPort: port,
      isPing: json['isPing'] as bool? ?? false,
    );
  }
}
