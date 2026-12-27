import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

enum DeviceType {
  phone,
  tablet,
  desktop,
  web,
  unknown;

  static DeviceType fromString(String val) {
    return DeviceType.values.firstWhere(
      (e) => e.name.toLowerCase() == val.toLowerCase(),
      orElse: () => DeviceType.unknown,
    );
  }
}

class DeviceInfo {
  final String id;
  final String name;
  final DeviceType deviceType;
  final List<String> ipAddresses;
  final int port;
  final String os;
  final int protocolVersion;
  final bool supports5Ghz;
  final String wifiBand;
  final DateTime lastSeen;

  bool get isOn24Ghz =>
      wifiBand.replaceAll(' ', '').toLowerCase() == '2.4ghz';

  DeviceInfo({
    required this.id,
    required this.name,
    required this.deviceType,
    required this.ipAddresses,
    required this.port,
    required this.os,
    this.protocolVersion = 1,
    this.supports5Ghz = false,
    this.wifiBand = 'unknown',
    DateTime? lastSeen,
  }) : lastSeen = lastSeen ?? DateTime.now();

  DeviceInfo copyWith({
    String? id,
    String? name,
    DeviceType? deviceType,
    List<String>? ipAddresses,
    int? port,
    String? os,
    int? protocolVersion,
    bool? supports5Ghz,
    String? wifiBand,
    DateTime? lastSeen,
  }) {
    return DeviceInfo(
      id: id ?? this.id,
      name: name ?? this.name,
      deviceType: deviceType ?? this.deviceType,
      ipAddresses: ipAddresses ?? this.ipAddresses,
      port: port ?? this.port,
      os: os ?? this.os,
      protocolVersion: protocolVersion ?? this.protocolVersion,
      supports5Ghz: supports5Ghz ?? this.supports5Ghz,
      wifiBand: wifiBand ?? this.wifiBand,
      lastSeen: lastSeen ?? this.lastSeen,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'deviceType': deviceType.name,
      'ipAddresses': ipAddresses,
      'port': port,
      'os': os,
      'protocolVersion': protocolVersion,
      'supports5Ghz': supports5Ghz,
      'wifiBand': wifiBand,
      'lastSeen': lastSeen.toIso8601String(),
    };
  }

  factory DeviceInfo.fromJson(Map<String, dynamic> json) {
    final rawPort = (json['port'] as num?)?.toInt() ?? 53318;
    final port = (rawPort >= 1 && rawPort <= 65535) ? rawPort : 53318;
    final rawIps = json['ipAddresses'];
    final ipAddresses = rawIps is List
        ? rawIps.map((e) => e.toString()).toList()
        : <String>[];

    return DeviceInfo(
      id: json['id'] is String ? json['id'] as String : 'unknown',
      name: json['name'] is String ? json['name'] as String : 'Device',
      deviceType: DeviceType.fromString(
        json['deviceType'] is String ? json['deviceType'] as String : 'unknown',
      ),
      ipAddresses: ipAddresses,
      port: port,
      os: json['os'] is String
          ? json['os'] as String
          : PlatformUtils.currentOsString,
      protocolVersion: (json['protocolVersion'] as num?)?.toInt() ?? 1,
      supports5Ghz:
          json['supports5Ghz'] is bool ? json['supports5Ghz'] as bool : false,
      wifiBand:
          json['wifiBand'] is String ? json['wifiBand'] as String : 'unknown',
      lastSeen: json['lastSeen'] is String
          ? DateTime.tryParse(json['lastSeen'] as String) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DeviceInfo && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'DeviceInfo(id: $id, name: $name, os: $os, ips: $ipAddresses:$port)';
}

class PlatformUtils {
  static String get currentOsString {
    if (kIsWeb) return 'web';
    try {
      switch (defaultTargetPlatform) {
        case TargetPlatform.android:
          return 'android';
        case TargetPlatform.iOS:
          return 'ios';
        case TargetPlatform.windows:
          return 'windows';
        case TargetPlatform.macOS:
          return 'macos';
        case TargetPlatform.linux:
          return 'linux';
        case TargetPlatform.fuchsia:
          return 'fuchsia';
      }
    } catch (_) {
      return 'unknown';
    }
  }
}
