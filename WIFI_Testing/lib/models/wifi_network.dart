class WifiNetwork {
  const WifiNetwork({
    required this.ssid,
    required this.rssi,
    required this.isOpen,
  });

  final String ssid;
  final int rssi;
  final bool isOpen;

  factory WifiNetwork.fromJson(Map<String, dynamic> json) {
    final Object? rssiValue = json['rssi'];
    final int parsedRssi = rssiValue is num
        ? rssiValue.round()
        : int.tryParse(rssiValue?.toString() ?? '') ?? -100;

    final Object? openValue = json['open'];
    final bool parsedOpen = openValue is bool
        ? openValue
        : openValue?.toString().toLowerCase() == 'true';

    return WifiNetwork(
      ssid: json['ssid']?.toString() ?? '',
      rssi: parsedRssi,
      isOpen: parsedOpen,
    );
  }

  String get quality {
    if (rssi >= -55) return 'Excellent';
    if (rssi >= -67) return 'Good';
    if (rssi >= -75) return 'Fair';
    return 'Weak';
  }

  int get signalLevel {
    if (rssi >= -55) return 4;
    if (rssi >= -67) return 3;
    if (rssi >= -75) return 2;
    return 1;
  }
}
