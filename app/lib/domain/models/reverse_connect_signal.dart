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

  factory ReverseConnectSignal.fromJson(Map<String, dynamic> json) => ReverseConnectSignal(
    targetDeviceId: json['targetDeviceId'] as String? ?? '',
    sessionId: json['sessionId'] as String? ?? '',
    senderDevice: DeviceInfo.fromJson(json['senderDevice'] as Map<String, dynamic>),
    senderIps: (json['senderIps'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
    senderPort: json['senderPort'] as int? ?? AppConstants.defaultTransferPort,
    isPing: json['isPing'] as bool? ?? false,
  );
}
