class DeviceStatus {
  const DeviceStatus({
    required this.wifiStatus,
    required this.staConnected,
    required this.storedCredentials,
    required this.storedSsid,
    required this.connectedSsid,
    required this.staIp,
    required this.rssi,
    required this.setupModeActive,
    required this.apSsid,
    required this.apIp,
  });

  final String wifiStatus;
  final bool staConnected;
  final bool storedCredentials;
  final String storedSsid;
  final String connectedSsid;
  final String staIp;
  final int rssi;
  final bool setupModeActive;
  final String apSsid;
  final String apIp;

  factory DeviceStatus.fromJson(Map<String, dynamic> json) {
    return DeviceStatus(
      wifiStatus: _asString(json['wifiStatus'], fallback: 'UNKNOWN'),
      staConnected: _asBool(json['staConnected']),
      storedCredentials: _asBool(json['storedCredentials']),
      storedSsid: _asString(json['storedSsid']),
      connectedSsid: _asString(json['connectedSsid']),
      staIp: _asString(json['staIp']),
      rssi: _asInt(json['rssi']),
      setupModeActive: _asBool(json['setupModeActive']),
      apSsid: _asString(json['apSsid']),
      apIp: _asString(json['apIp']),
    );
  }

  static String _asString(Object? value, {String fallback = ''}) {
    if (value == null) return fallback;
    return value.toString();
  }

  static bool _asBool(Object? value) {
    if (value is bool) return value;
    if (value is num) return value != 0;

    final String normalized = value?.toString().toLowerCase() ?? '';
    return normalized == 'true' || normalized == '1' || normalized == 'yes';
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.round();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}
