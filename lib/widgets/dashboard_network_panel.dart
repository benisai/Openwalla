import 'package:flutter/material.dart';
import 'package:openwalla/models/ethernet_port.dart';

/// Compact overview of local LAN/VLAN networks and active access points.
class DashboardNetworkPanel extends StatelessWidget {
  const DashboardNetworkPanel({
    super.key,
    required this.data,
    required this.onNetwork,
    required this.onWifi,
    this.showWifi = true,
  });

  final Map<String, dynamic> data;
  final VoidCallback onNetwork;
  final VoidCallback onWifi;
  final bool showWifi;

  static const _cyan = Color(0xFF18AEEA);
  static const _green = Color(0xFF20CF70);
  static const _orange = Color(0xFFF27C24);

  static bool _true(Object? value) =>
      value == true || value == 1 || value == '1';
  static bool _false(Object? value) =>
      value == false || value == 0 || value == '0';

  bool _isLocalNetwork(Map interface, String name) {
    final lower = name.toLowerCase();
    final protocol = '${interface['proto'] ?? ''}'.toLowerCase();
    if (lower == 'loopback' ||
        lower == 'lo' ||
        RegExp(
          r'^(?:wan|wwan|vpn|wg|tun|tap|tailscale|zerotier)',
        ).hasMatch(lower) ||
        const {
          'dhcpv6',
          'wireguard',
          'ppp',
          'pppoe',
          'pptp',
          'l2tp',
          'openvpn',
          'relay',
          'gre',
          'gretap',
          'ipip',
          '6in4',
          '6to4',
          '6rd',
        }.contains(protocol)) {
      return false;
    }
    final localName = RegExp(
      r'^(?:lan|vlan)(?:[0-9]+|[_-].*)?$',
    ).hasMatch(lower);
    final routes = interface['route'];
    if (!localName &&
        routes is List &&
        routes.whereType<Map>().any(
          (route) =>
              (route['target'] == '0.0.0.0' || route['target'] == '::') &&
              (route['mask'] == null || '${route['mask']}' == '0'),
        )) {
      return false;
    }
    final devices = data['networkDevices'];
    for (final key in ['device', 'l3_device']) {
      final device = '${interface[key] ?? ''}';
      final info = devices is Map ? devices[device] : null;
      if (info is Map && _true(info['tunnel'])) return false;
    }
    if (localName) return true;
    return ['device', 'l3_device'].any((key) {
      final device = '${interface[key] ?? ''}';
      final info = devices is Map ? devices[device] : null;
      return device.startsWith('br-') ||
          RegExp(r'^.+\.[0-9]+$').hasMatch(device) ||
          (info is Map &&
              (_true(info['bridge']) ||
                  const {'bridge', '8021q', '8021ad'}.contains(info['type'])));
    });
  }

  List<({String name, bool? up})>? get _networks {
    final dump = data['interfaceDump'];
    final interfaces = dump is Map ? dump['interface'] : null;
    if (interfaces is! List) return null;
    final networks = <String, bool?>{};
    for (final interface in interfaces.whereType<Map>()) {
      final name = '${interface['interface'] ?? ''}'.trim();
      if (name.isEmpty || !_isLocalNetwork(interface, name)) continue;
      final state = interface['up'];
      networks[name] = _true(state)
          ? true
          : _false(state)
          ? false
          : null;
    }
    return [
      for (final entry in networks.entries) (name: entry.key, up: entry.value),
    ];
  }

  List<EthernetPort>? get _ports {
    final cached = data['ethernetPorts'];
    if (cached is! List) {
      return EthernetPort.discover(devices: data['networkDevices']);
    }
    return [
      for (final port in cached.whereType<Map>())
        if (port['name'] is String && (port['name'] as String).isNotEmpty)
          EthernetPort(
            port['name'],
            '${port['label'] ?? port['name']}',
            _true(port['up'])
                ? true
                : _false(port['up'])
                ? false
                : null,
          ),
    ];
  }

  int? get _wifiCount {
    final wireless = data['wireless'];
    if (wireless is! Map) return null;
    final accessPoints = <String>{};
    for (final entry in wireless.entries) {
      final radio = entry.value;
      if (radio is! Map || _false(radio['up']) || _true(radio['disabled'])) {
        continue;
      }
      final interfaces = radio['interfaces'];
      if (interfaces is! List) continue;
      for (var index = 0; index < interfaces.length; index++) {
        final interface = interfaces[index];
        if (interface is! Map || _false(interface['up'])) continue;
        final config = interface['config'] is Map
            ? interface['config'] as Map
            : const {};
        final info = interface['iwinfo'] is Map
            ? interface['iwinfo'] as Map
            : const {};
        if (_true(config['disabled'])) continue;
        final mode = '${config['mode'] ?? info['mode'] ?? ''}'.toLowerCase();
        if (mode != 'ap' && mode != 'master' && mode != 'ap-wds') continue;
        // Count access-point interfaces, not unique SSIDs or repeater uplinks.
        accessPoints.add(
          '${entry.key}:${interface['section'] ?? interface['ifname'] ?? interface['name'] ?? index}',
        );
      }
    }
    return accessPoints.length;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final networks = _networks;
    final ports = _ports;
    return Row(
      key: const ValueKey('dashboard-network-panel'),
      children: [
        Icon(Icons.public_rounded, color: _cyan, size: 30),
        const SizedBox(width: 10),
        Expanded(
          flex: 3,
          child: InkWell(
            key: const ValueKey('dashboard-network-open'),
            onTap: onNetwork,
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'Network',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (ports == null || ports.isEmpty)
                    Text(
                      ports == null ? 'Ports unavailable' : 'No Ethernet ports',
                      style: Theme.of(context).textTheme.labelSmall,
                    )
                  else
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 3,
                        children: [
                          for (final port in ports.take(4))
                            Tooltip(
                              message:
                                  '${port.label}: ${port.up == null
                                      ? 'Unknown'
                                      : port.up!
                                      ? 'Up'
                                      : 'Down'}',
                              child: Semantics(
                                label:
                                    '${port.label}: ${port.up == null
                                        ? 'Unknown'
                                        : port.up!
                                        ? 'Up'
                                        : 'Down'}',
                                child: Container(
                                  key: ValueKey('network-port-${port.name}'),
                                  width: 16,
                                  height: 12,
                                  decoration: BoxDecoration(
                                    color: port.up == null
                                        ? colors.onSurfaceVariant.withValues(
                                            alpha: 0.25,
                                          )
                                        : port.up!
                                        ? _green
                                        : _orange,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                  child: Icon(
                                    Icons.settings_ethernet_rounded,
                                    size: 12,
                                    color: port.up == null
                                        ? colors.onSurfaceVariant
                                        : Colors.black87,
                                  ),
                                ),
                              ),
                            ),
                          if (ports.length > 4)
                            Tooltip(
                              message:
                                  '${ports.length - 4} more Ethernet ports',
                              child: Text(
                                '+${ports.length - 4}',
                                key: const ValueKey('network-port-overflow'),
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0,
                                    ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: _metric(
            context,
            icon: Icons.account_tree_outlined,
            count: networks?.length,
            label: 'Networks',
            tooltip: 'LAN and VLAN networks',
            onTap: onNetwork,
          ),
        ),
        if (showWifi) ...[
          Container(
            width: 1,
            height: 32,
            margin: const EdgeInsets.symmetric(horizontal: 8),
            color: colors.outlineVariant.withValues(alpha: 0.5),
          ),
          Expanded(
            flex: 2,
            child: _metric(
              context,
              icon: Icons.wifi_rounded,
              count: _wifiCount,
              label: 'Wi-Fi',
              tooltip: 'Active Wi-Fi access points',
              onTap: onWifi,
            ),
          ),
        ],
      ],
    );
  }

  Widget _metric(
    BuildContext context, {
    required IconData icon,
    required int? count,
    required String label,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        label: '$tooltip: ${count ?? 'unavailable'}',
        button: true,
        excludeSemantics: true,
        child: InkWell(
          key: ValueKey('dashboard-network-$label'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(4),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 22, color: _cyan),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${count ?? '--'} $label',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
