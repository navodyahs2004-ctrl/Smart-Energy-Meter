import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/device_status.dart';
import '../models/wifi_network.dart';

class Esp32ApiException implements Exception {
  const Esp32ApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

class Esp32ApiService {
  Esp32ApiService({
    String baseUrl = 'http://192.168.4.1',
    http.Client? client,
  })  : _baseUrl = normalizeBaseUrl(baseUrl),
        _client = client ?? http.Client();

  static const Duration _timeout = Duration(seconds: 8);

  final http.Client _client;
  String _baseUrl;

  String get baseUrl => _baseUrl;

  set baseUrl(String value) {
    _baseUrl = normalizeBaseUrl(value);
  }

  static String normalizeBaseUrl(String input) {
    String value = input.trim();

    if (value.isEmpty) {
      throw const Esp32ApiException('Enter the ESP32 address.');
    }

    if (!value.contains('://')) {
      value = 'http://$value';
    }

    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }

    final Uri uri = Uri.tryParse(value) ?? Uri();

    if (!uri.hasScheme ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw const Esp32ApiException(
        'Use a valid address such as http://192.168.4.1',
      );
    }

    return value;
  }

  Uri _uri(String path) => Uri.parse('$_baseUrl$path');

  Future<DeviceStatus> getStatus() async {
    final http.Response response = await _get('/status');
    final Map<String, dynamic> json = _decodeObject(response.body);
    return DeviceStatus.fromJson(json);
  }

  Future<List<WifiNetwork>> scanNetworks() async {
    final http.Response response = await _get('/scan');
    final Map<String, dynamic> json = _decodeObject(response.body);

    final Object? rawNetworks = json['networks'];
    if (rawNetworks is! List) return const <WifiNetwork>[];

    final List<WifiNetwork> networks = rawNetworks
        .whereType<Map>()
        .map(
          (Map item) => WifiNetwork.fromJson(
            Map<String, dynamic>.from(item),
          ),
        )
        .where((WifiNetwork network) => network.ssid.isNotEmpty)
        .toList();

    networks.sort(
      (WifiNetwork first, WifiNetwork second) =>
          second.rssi.compareTo(first.rssi),
    );

    return networks;
  }

  Future<String> saveWifi({
    required String ssid,
    required String password,
  }) async {
    final http.Response response = await _post(
      '/save',
      body: <String, String>{
        'ssid': ssid,
        'password': password,
      },
    );

    return _messageFromResponse(
      response.body,
      fallback: 'Credentials saved. The ESP32 is restarting.',
    );
  }

  Future<String> forgetWifi() async {
    final http.Response response = await _post('/forget');
    return _messageFromResponse(
      response.body,
      fallback: 'Saved Wi-Fi credentials were removed.',
    );
  }

  Future<String> startSetupMode() async {
    final http.Response response = await _post('/setup/start');
    return _messageFromResponse(
      response.body,
      fallback: 'Setup hotspot started.',
    );
  }

  Future<String> stopSetupMode() async {
    final http.Response response = await _post('/setup/stop');
    return _messageFromResponse(
      response.body,
      fallback: 'Setup hotspot is stopping.',
    );
  }

  Future<http.Response> _get(String path) async {
    try {
      final http.Response response =
          await _client.get(_uri(path)).timeout(_timeout);
      return _validate(response);
    } on TimeoutException {
      throw const Esp32ApiException(
        'The ESP32 did not respond within 8 seconds.',
      );
    } on http.ClientException catch (error) {
      throw Esp32ApiException(
        'Network request failed: ${error.message}',
      );
    } on FormatException {
      throw const Esp32ApiException('The ESP32 address is invalid.');
    }
  }

  Future<http.Response> _post(
    String path, {
    Map<String, String>? body,
  }) async {
    try {
      final http.Response response = await _client
          .post(
            _uri(path),
            headers: const <String, String>{
              'Content-Type': 'application/x-www-form-urlencoded',
            },
            body: body,
          )
          .timeout(_timeout);

      return _validate(response);
    } on TimeoutException {
      throw const Esp32ApiException(
        'The ESP32 did not respond within 8 seconds.',
      );
    } on http.ClientException catch (error) {
      throw Esp32ApiException(
        'Network request failed: ${error.message}',
      );
    } on FormatException {
      throw const Esp32ApiException('The ESP32 address is invalid.');
    }
  }

  http.Response _validate(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }

    final String message = _messageFromResponse(
      response.body,
      fallback: 'ESP32 returned HTTP ${response.statusCode}.',
    );

    throw Esp32ApiException(message);
  }

  Map<String, dynamic> _decodeObject(String text) {
    try {
      final Object? decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } on FormatException {
      // Converted to a clearer API error below.
    }

    throw const Esp32ApiException(
      'The ESP32 returned an invalid JSON response.',
    );
  }

  String _messageFromResponse(
    String text, {
    required String fallback,
  }) {
    if (text.trim().isEmpty) return fallback;

    try {
      final Object? decoded = jsonDecode(text);

      if (decoded is Map) {
        final Object? message = decoded['message'];
        final Object? error = decoded['error'];

        if (message != null && message.toString().trim().isNotEmpty) {
          return message.toString();
        }

        if (error != null && error.toString().trim().isNotEmpty) {
          return error.toString();
        }
      }
    } on FormatException {
      // Plain-text responses are also supported.
    }

    return text.trim();
  }

  void dispose() {
    _client.close();
  }
}
