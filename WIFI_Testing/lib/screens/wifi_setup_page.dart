import 'package:flutter/material.dart';

import '../models/device_status.dart';
import '../models/wifi_network.dart';
import '../services/esp32_api_service.dart';
import '../widgets/app_section_card.dart';

class WifiSetupPage extends StatefulWidget {
  const WifiSetupPage({super.key});

  @override
  State<WifiSetupPage> createState() => _WifiSetupPageState();
}

class _WifiSetupPageState extends State<WifiSetupPage> {
  final TextEditingController _baseUrlController =
      TextEditingController(text: 'http://192.168.4.1');
  final TextEditingController _ssidController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  late final Esp32ApiService _api;

  DeviceStatus? _status;
  List<WifiNetwork> _networks = const <WifiNetwork>[];
  WifiNetwork? _selectedNetwork;

  bool _hidePassword = true;
  bool _initialLoading = true;
  String? _busyAction;
  String? _errorMessage;
  DateTime? _lastUpdated;

  bool get _isBusy => _busyAction != null;

  @override
  void initState() {
    super.initState();
    _api = Esp32ApiService();
    _refreshStatus(showSuccessMessage: false);
  }

  @override
  void dispose() {
    _api.dispose();
    _baseUrlController.dispose();
    _ssidController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _configureApiAddress() async {
    _api.baseUrl = _baseUrlController.text;
    _baseUrlController.text = _api.baseUrl;
  }

  Future<void> _refreshStatus({
    bool showSuccessMessage = true,
  }) async {
    if (_isBusy && !_initialLoading) return;

    setState(() {
      _busyAction = 'status';
      _errorMessage = null;
    });

    try {
      await _configureApiAddress();
      final DeviceStatus status = await _api.getStatus();

      if (!mounted) return;

      setState(() {
        _status = status;
        _lastUpdated = DateTime.now();

        if (_ssidController.text.trim().isEmpty &&
            status.storedSsid.isNotEmpty) {
          _ssidController.text = status.storedSsid;
        }
      });

      if (showSuccessMessage) {
        _showSnackBar(
          message: 'ESP32 status updated.',
          icon: Icons.check_circle_outline,
        );
      }
    } on Esp32ApiException catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = error.message);
    } finally {
      if (mounted) {
        setState(() {
          _busyAction = null;
          _initialLoading = false;
        });
      }
    }
  }

  Future<void> _scanNetworks() async {
    if (_isBusy) return;

    setState(() {
      _busyAction = 'scan';
      _errorMessage = null;
      _networks = const <WifiNetwork>[];
    });

    try {
      await _configureApiAddress();
      final List<WifiNetwork> networks = await _api.scanNetworks();

      if (!mounted) return;

      setState(() {
        _networks = networks;
        _lastUpdated = DateTime.now();
      });

      _showSnackBar(
        message: 'Found ${networks.length} Wi-Fi network(s).',
        icon: Icons.wifi_find,
      );
    } on Esp32ApiException catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = error.message);
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  Future<void> _saveWifi() async {
    if (_isBusy) return;

    final String ssid = _ssidController.text.trim();
    final String password = _passwordController.text;

    if (ssid.isEmpty) {
      _showSnackBar(
        message: 'Select or enter a Wi-Fi network name.',
        isError: true,
        icon: Icons.error_outline,
      );
      return;
    }

    final bool openNetwork = _selectedNetwork?.ssid == ssid &&
        (_selectedNetwork?.isOpen ?? false);

    if (!openNetwork && password.isEmpty) {
      final bool continueWithoutPassword = await _confirm(
        title: 'No password entered',
        message:
            'Continue only when “$ssid” is an open Wi-Fi network.',
        confirmText: 'Continue',
      );

      if (!continueWithoutPassword) return;
    }

    final bool confirmed = await _confirm(
      title: 'Save Wi-Fi connection?',
      message:
          'The ESP32 will save “$ssid” and restart. Its setup hotspot may disappear.',
      confirmText: 'Save and restart',
    );

    if (!confirmed || !mounted) return;

    setState(() {
      _busyAction = 'save';
      _errorMessage = null;
    });

    try {
      await _configureApiAddress();

      final String message = await _api.saveWifi(
        ssid: ssid,
        password: password,
      );

      if (!mounted) return;

      await showDialog<void>(
        context: context,
        builder: (BuildContext context) {
          return AlertDialog(
            icon: const Icon(Icons.restart_alt_rounded),
            title: const Text('ESP32 is restarting'),
            content: Text(
              '$message\n\n'
              'Reconnect your phone to the selected router. '
              'Then replace the app address with the ESP32 router IP '
              'shown in Serial Monitor.',
            ),
            actions: <Widget>[
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Understood'),
              ),
            ],
          );
        },
      );
    } on Esp32ApiException catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = error.message);
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  Future<void> _forgetWifi() async {
    if (_isBusy) return;

    final bool confirmed = await _confirm(
      title: 'Forget saved Wi-Fi?',
      message:
          'The ESP32 will erase the saved router SSID and password, then return to setup mode.',
      confirmText: 'Forget Wi-Fi',
      destructive: true,
    );

    if (!confirmed || !mounted) return;

    await _runAction(
      name: 'forget',
      action: _api.forgetWifi,
      successIcon: Icons.delete_outline,
      afterSuccess: () {
        _ssidController.clear();
        _passwordController.clear();
        _selectedNetwork = null;
      },
    );
  }

  Future<void> _startSetupMode() async {
    await _runAction(
      name: 'start',
      action: _api.startSetupMode,
      successIcon: Icons.wifi_tethering,
    );
  }

  Future<void> _stopSetupMode() async {
    if (_isBusy) return;

    final bool confirmed = await _confirm(
      title: 'Stop the setup hotspot?',
      message:
          'The phone may immediately lose its connection to the ESP32.',
      confirmText: 'Stop hotspot',
      destructive: true,
    );

    if (!confirmed || !mounted) return;

    await _runAction(
      name: 'stop',
      action: _api.stopSetupMode,
      successIcon: Icons.wifi_off,
      refreshAfterward: false,
    );
  }

  Future<void> _runAction({
    required String name,
    required Future<String> Function() action,
    required IconData successIcon,
    VoidCallback? afterSuccess,
    bool refreshAfterward = true,
  }) async {
    if (_isBusy) return;

    setState(() {
      _busyAction = name;
      _errorMessage = null;
    });

    try {
      await _configureApiAddress();
      final String message = await action();

      if (!mounted) return;

      afterSuccess?.call();

      _showSnackBar(
        message: message,
        icon: successIcon,
      );

      if (refreshAfterward) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (mounted) {
          setState(() => _busyAction = null);
          await _refreshStatus(showSuccessMessage: false);
          return;
        }
      }
    } on Esp32ApiException catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = error.message);
    } finally {
      if (mounted && _busyAction != null) {
        setState(() => _busyAction = null);
      }
    }
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String confirmText,
    bool destructive = false,
  }) async {
    final bool? result = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: destructive
                  ? FilledButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.error,
                      foregroundColor: Theme.of(context).colorScheme.onError,
                    )
                  : null,
              onPressed: () => Navigator.pop(context, true),
              child: Text(confirmText),
            ),
          ],
        );
      },
    );

    return result ?? false;
  }

  void _showSnackBar({
    required String message,
    required IconData icon,
    bool isError = false,
  }) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor:
              isError ? colors.errorContainer : colors.inverseSurface,
          content: Row(
            children: <Widget>[
              Icon(
                icon,
                color: isError
                    ? colors.onErrorContainer
                    : colors.onInverseSurface,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    color: isError
                        ? colors.onErrorContainer
                        : colors.onInverseSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
  }

  void _selectNetwork(WifiNetwork network) {
    setState(() {
      _selectedNetwork = network;
      _ssidController.text = network.ssid;
      if (network.isOpen) _passwordController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool reachable = _status != null && _errorMessage == null;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'ESP32 Wi-Fi Setup',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        centerTitle: false,
        actions: <Widget>[
          IconButton(
            tooltip: 'Refresh status',
            onPressed: _isBusy ? null : _refreshStatus,
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => _refreshStatus(showSuccessMessage: false),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: <Widget>[
              _buildHero(context, reachable),
              const SizedBox(height: 16),
              _buildConnectionAddressCard(context),
              if (_errorMessage != null) ...<Widget>[
                const SizedBox(height: 16),
                _buildErrorBanner(context),
              ],
              const SizedBox(height: 16),
              _buildStatusCard(context),
              const SizedBox(height: 16),
              _buildNetworkCard(context),
              const SizedBox(height: 16),
              _buildCredentialsCard(context),
              const SizedBox(height: 16),
              _buildAdvancedCard(context),
              const SizedBox(height: 18),
              Center(
                child: Text(
                  'ESP32 local provisioning • HTTP ${_api.baseUrl}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHero(BuildContext context, bool reachable) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final DeviceStatus? status = _status;

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: <Color>[
            colors.primary,
            colors.tertiary,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: colors.primary.withOpacity(0.25),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.16),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Icon(
                  Icons.router_rounded,
                  color: Colors.white,
                  size: 30,
                ),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Device provisioning',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 22,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Scan, select and save router credentials securely over the local ESP32 network.',
                      style: TextStyle(
                        color: Color(0xE6FFFFFF),
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              _HeroPill(
                icon: reachable
                    ? Icons.check_circle_rounded
                    : Icons.error_outline_rounded,
                label: reachable ? 'ESP32 reachable' : 'Not connected',
              ),
              _HeroPill(
                icon: status?.staConnected == true
                    ? Icons.wifi_rounded
                    : Icons.wifi_off_rounded,
                label: status?.staConnected == true
                    ? 'Router connected'
                    : 'Router offline',
              ),
              _HeroPill(
                icon: Icons.settings_input_antenna_rounded,
                label: status?.setupModeActive == true
                    ? 'Setup AP active'
                    : 'Setup AP inactive',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildConnectionAddressCard(BuildContext context) {
    return AppSectionCard(
      title: 'ESP32 connection',
      subtitle: 'Use 192.168.4.1 in setup mode or the router IP later.',
      icon: Icons.link_rounded,
      trailing: _busyAction == 'status'
          ? const SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            )
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: TextField(
              controller: _baseUrlController,
              enabled: !_isBusy,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.done,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'ESP32 address',
                hintText: 'http://192.168.4.1',
                prefixIcon: Icon(Icons.language_rounded),
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => _refreshStatus(),
            ),
          ),
          const SizedBox(width: 10),
          FilledButton.icon(
            onPressed: _isBusy ? null : _refreshStatus,
            icon: const Icon(Icons.cable_rounded),
            label: const Text('Test'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 56),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            Icons.error_outline_rounded,
            color: colors.onErrorContainer,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '${_errorMessage!}\n\n'
              'Check that the phone is connected to the ESP32 hotspot, '
              'mobile data/VPN is not redirecting traffic, and the address is correct.',
              style: TextStyle(
                color: colors.onErrorContainer,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusCard(BuildContext context) {
    final DeviceStatus? status = _status;
    final String lastUpdated = _lastUpdated == null
        ? 'Not updated'
        : TimeOfDay.fromDateTime(_lastUpdated!).format(context);

    return AppSectionCard(
      title: 'Device status',
      subtitle: 'Live information reported by the ESP32.',
      icon: Icons.monitor_heart_outlined,
      child: Column(
        children: <Widget>[
          _StatusRow(
            label: 'Setup hotspot',
            value: status?.apSsid.isNotEmpty == true
                ? status!.apSsid
                : 'Not active',
            icon: Icons.wifi_tethering,
          ),
          _StatusRow(
            label: 'Hotspot IP',
            value: status?.apIp.isNotEmpty == true ? status!.apIp : '—',
            icon: Icons.lan_outlined,
          ),
          _StatusRow(
            label: 'Router connection',
            value: status?.staConnected == true ? 'Connected' : 'Disconnected',
            icon: status?.staConnected == true
                ? Icons.check_circle_outline
                : Icons.cancel_outlined,
            positive: status?.staConnected == true,
          ),
          _StatusRow(
            label: 'Router SSID',
            value: status?.connectedSsid.isNotEmpty == true
                ? status!.connectedSsid
                : '—',
            icon: Icons.router_outlined,
          ),
          _StatusRow(
            label: 'Router IP',
            value: status?.staIp.isNotEmpty == true ? status!.staIp : '—',
            icon: Icons.pin_outlined,
          ),
          _StatusRow(
            label: 'Signal',
            value: status?.staConnected == true
                ? '${status!.rssi} dBm'
                : 'Unavailable',
            icon: Icons.network_cell_rounded,
          ),
          _StatusRow(
            label: 'Credentials stored',
            value: status?.storedCredentials == true ? 'Yes' : 'No',
            icon: Icons.key_outlined,
            positive: status?.storedCredentials == true,
          ),
          _StatusRow(
            label: 'Last updated',
            value: lastUpdated,
            icon: Icons.schedule_rounded,
            showDivider: false,
          ),
        ],
      ),
    );
  }

  Widget _buildNetworkCard(BuildContext context) {
    return AppSectionCard(
      title: 'Available networks',
      subtitle: 'The ESP32 performs the scan, not the phone.',
      icon: Icons.wifi_find_rounded,
      trailing: FilledButton.tonalIcon(
        onPressed: _isBusy ? null : _scanNetworks,
        icon: _busyAction == 'scan'
            ? const SizedBox.square(
                dimension: 17,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.radar_rounded),
        label: Text(_busyAction == 'scan' ? 'Scanning' : 'Scan'),
      ),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: _busyAction == 'scan'
            ? const _LoadingNetworks()
            : _networks.isEmpty
                ? const _EmptyNetworks()
                : Column(
                    key: const ValueKey<String>('networks'),
                    children: _networks
                        .map(
                          (WifiNetwork network) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _NetworkTile(
                              network: network,
                              selected:
                                  _selectedNetwork?.ssid == network.ssid,
                              onTap: () => _selectNetwork(network),
                            ),
                          ),
                        )
                        .toList(),
                  ),
      ),
    );
  }

  Widget _buildCredentialsCard(BuildContext context) {
    final bool selectedIsOpen = _selectedNetwork?.isOpen == true &&
        _selectedNetwork?.ssid == _ssidController.text.trim();

    return AppSectionCard(
      title: 'Router credentials',
      subtitle: 'The password is sent in the POST body, not in the URL.',
      icon: Icons.lock_outline_rounded,
      child: Column(
        children: <Widget>[
          TextField(
            controller: _ssidController,
            enabled: !_isBusy,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Wi-Fi name (SSID)',
              hintText: 'Select a network or enter it manually',
              prefixIcon: Icon(Icons.wifi_rounded),
              border: OutlineInputBorder(),
            ),
            onChanged: (String value) {
              if (_selectedNetwork?.ssid != value.trim()) {
                setState(() => _selectedNetwork = null);
              }
            },
          ),
          const SizedBox(height: 13),
          TextField(
            controller: _passwordController,
            enabled: !_isBusy && !selectedIsOpen,
            obscureText: _hidePassword,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _saveWifi(),
            decoration: InputDecoration(
              labelText:
                  selectedIsOpen ? 'Open network' : 'Wi-Fi password',
              hintText: selectedIsOpen
                  ? 'No password required'
                  : 'Enter router password',
              prefixIcon: const Icon(Icons.password_rounded),
              suffixIcon: IconButton(
                tooltip: _hidePassword ? 'Show password' : 'Hide password',
                onPressed: selectedIsOpen
                    ? null
                    : () {
                        setState(() => _hidePassword = !_hidePassword);
                      },
                icon: Icon(
                  _hidePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _isBusy ? null : _saveWifi,
              icon: _busyAction == 'save'
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.save_rounded),
              label: Text(
                _busyAction == 'save'
                    ? 'Saving credentials...'
                    : 'Save Wi-Fi and restart ESP32',
              ),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAdvancedCard(BuildContext context) {
    return AppSectionCard(
      title: 'Device controls',
      subtitle:
          'Maintenance actions for the local setup hotspot and saved credentials.',
      icon: Icons.tune_rounded,
      child: Column(
        children: <Widget>[
          _ActionTile(
            icon: Icons.wifi_tethering_rounded,
            title: 'Start setup hotspot',
            subtitle: 'Enable the ESP32 access point.',
            loading: _busyAction == 'start',
            enabled: !_isBusy,
            onPressed: _startSetupMode,
          ),
          const Divider(height: 1),
          _ActionTile(
            icon: Icons.wifi_off_rounded,
            title: 'Stop setup hotspot',
            subtitle: 'This may disconnect the current phone.',
            loading: _busyAction == 'stop',
            enabled: !_isBusy,
            onPressed: _stopSetupMode,
          ),
          const Divider(height: 1),
          _ActionTile(
            icon: Icons.delete_forever_outlined,
            title: 'Forget saved Wi-Fi',
            subtitle: 'Erase the stored router SSID and password.',
            loading: _busyAction == 'forget',
            enabled: !_isBusy,
            destructive: true,
            onPressed: _forgetWifi,
          ),
        ],
      ),
    );
  }
}

class _HeroPill extends StatelessWidget {
  const _HeroPill({
    required this.icon,
    required this.label,
  });

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.15),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withOpacity(0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 17, color: Colors.white),
          const SizedBox(width: 7),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.label,
    required this.value,
    required this.icon,
    this.positive,
    this.showDivider = true,
  });

  final String label;
  final String value;
  final IconData icon;
  final bool? positive;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    Color valueColor = colors.onSurface;
    if (positive == true) valueColor = const Color(0xFF138A56);
    if (positive == false) valueColor = colors.error;

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(
            children: <Widget>[
              Icon(
                icon,
                size: 20,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  value,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: valueColor,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (showDivider) const Divider(height: 1),
      ],
    );
  }
}

class _NetworkTile extends StatelessWidget {
  const _NetworkTile({
    required this.network,
    required this.selected,
    required this.onTap,
  });

  final WifiNetwork network;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Material(
      color: selected ? colors.primaryContainer : colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(17),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(17),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(17),
            border: Border.all(
              color: selected ? colors.primary : colors.outlineVariant,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: <Widget>[
              _SignalIcon(level: network.signalLevel),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      network.ssid,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${network.quality} • ${network.rssi} dBm',
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                network.isOpen
                    ? Icons.lock_open_rounded
                    : Icons.lock_outline_rounded,
                size: 19,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: selected ? colors.primary : colors.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SignalIcon extends StatelessWidget {
  const _SignalIcon({required this.level});

  final int level;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final IconData icon = switch (level) {
      4 => Icons.signal_wifi_4_bar_rounded,
      3 => Icons.network_wifi_3_bar_rounded,
      2 => Icons.network_wifi_2_bar_rounded,
      _ => Icons.network_wifi_1_bar_rounded,
    };

    return Container(
      width: 43,
      height: 43,
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(
        icon,
        color: colors.onPrimaryContainer,
      ),
    );
  }
}

class _LoadingNetworks extends StatelessWidget {
  const _LoadingNetworks();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      key: ValueKey<String>('loading'),
      padding: EdgeInsets.symmetric(vertical: 20),
      child: Column(
        children: <Widget>[
          CircularProgressIndicator(),
          SizedBox(height: 14),
          Text('ESP32 is scanning nearby Wi-Fi networks...'),
        ],
      ),
    );
  }
}

class _EmptyNetworks extends StatelessWidget {
  const _EmptyNetworks();

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Container(
      key: const ValueKey<String>('empty'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        children: <Widget>[
          Icon(
            Icons.wifi_find_rounded,
            size: 36,
            color: colors.primary,
          ),
          const SizedBox(height: 10),
          const Text(
            'No scan results yet',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            'Connect to the ESP32 hotspot, then press Scan.',
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.loading,
    required this.enabled,
    required this.onPressed,
    this.destructive = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool loading;
  final bool enabled;
  final VoidCallback onPressed;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 5),
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: destructive
              ? colors.errorContainer
              : colors.secondaryContainer,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(
          icon,
          color: destructive
              ? colors.onErrorContainer
              : colors.onSecondaryContainer,
        ),
      ),
      title: Text(
        title,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          color: destructive ? colors.error : null,
        ),
      ),
      subtitle: Text(subtitle),
      trailing: loading
          ? const SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            )
          : const Icon(Icons.chevron_right_rounded),
      enabled: enabled,
      onTap: enabled ? onPressed : null,
    );
  }
}
