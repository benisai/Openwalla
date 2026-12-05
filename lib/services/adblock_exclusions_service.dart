import 'dart:io';

class AdblockExclusions {
  final String section;
  final bool supported;
  final bool enabled;
  final List<String> macs;
  final String ipv4;
  final String ipv6;

  const AdblockExclusions({
    required this.section,
    required this.supported,
    required this.enabled,
    required this.macs,
    required this.ipv4,
    required this.ipv6,
  });
}

class AdblockExclusionsService {
  final Future<dynamic> Function(
    String object,
    String method,
    Map<String, dynamic> params,
  )
  call;
  AdblockExclusionsService({required this.call});

  static bool validMac(String value) =>
      RegExp(r'^(?:[0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$').hasMatch(value);
  static bool validDns(String value, InternetAddressType type) =>
      value.isEmpty ||
      (!value.contains('%') && InternetAddress.tryParse(value)?.type == type);

  Map _data(dynamic result) {
    if (result is! List || result.isEmpty || result.first != 0) {
      throw StateError('The router rejected the AdBlock exclusions request.');
    }
    return result.length > 1 && result[1] is Map ? result[1] as Map : {};
  }

  Future<Map> _config() async {
    final values = _data(
      await call('uci', 'get', {'config': 'adblock'}),
    )['values'];
    if (values is Map) {
      for (final entry in values.entries) {
        if (entry.value is Map && entry.value['.type'] == 'adblock') {
          return {'section': entry.key.toString(), 'values': entry.value};
        }
      }
    }
    throw StateError('AdBlock configuration was not found.');
  }

  Future<String> _exec(String command) async {
    final data = _data(
      await call('file', 'exec', {
        'command': '/bin/sh',
        'params': ['-c', command],
      }),
    );
    if (data['code'] != 0) {
      throw StateError('The router could not apply AdBlock exclusions.');
    }
    return data['stdout']?.toString().trim() ?? '';
  }

  Future<bool> _supported() async =>
      await _exec(
        'if command -v nft >/dev/null 2>&1 && grep -q adb_nftmacallow /usr/bin/adblock.sh; then echo supported; fi',
      ) ==
      'supported';

  static List<String> _list(dynamic value) =>
      (value is List
              ? value.map((item) => item.toString())
              : (value?.toString() ?? '').split(RegExp(r'\s+')))
          .where((item) => item.isNotEmpty)
          .toList();

  Future<AdblockExclusions> load() async {
    final config = await _config();
    final values = config['values'] as Map;
    return AdblockExclusions(
      section: config['section'] as String,
      supported: await _supported(),
      enabled: values['adb_nftallow']?.toString() == '1',
      macs: _list(
        values['adb_nftmacallow'],
      ).map((mac) => mac.toLowerCase()).toList(),
      ipv4: values['adb_allowdnsv4']?.toString() ?? '1.1.1.1',
      ipv6: values['adb_allowdnsv6']?.toString() ?? '2606:4700:4700::1111',
    );
  }

  Future<void> save({
    required Set<String> macs,
    required String ipv4,
    required String ipv6,
  }) async {
    final v4 = ipv4.trim();
    final v6 = ipv6.trim();
    if (macs.any((mac) => !validMac(mac)) ||
        !validDns(v4, InternetAddressType.IPv4) ||
        !validDns(v6, InternetAddressType.IPv6) ||
        (macs.isNotEmpty && v4.isEmpty && v6.isEmpty)) {
      throw ArgumentError(
        'Select valid devices and enter a valid DNS resolver.',
      );
    }
    if (!await _supported()) {
      throw StateError(
        'Update AdBlock to a version with nftables device exclusions.',
      );
    }
    // Re-read only this policy so a stale page cannot overwrite feeds or other DNS policies.
    final config = await _config();
    final section = config['section'] as String;
    final values = config['values'] as Map;
    if (values['adb_enabled']?.toString() != '1') {
      throw StateError('Enable AdBlock before changing exclusions.');
    }
    final keepInterfaces =
        values['adb_nftallow']?.toString() == '1' &&
        _list(values['adb_nftdevallow']).isNotEmpty;
    if (keepInterfaces && v4.isEmpty && v6.isEmpty) {
      throw ArgumentError(
        'Existing interface exclusions require a DNS resolver.',
      );
    }
    if (macs.isNotEmpty &&
        values['adb_nftallow']?.toString() != '1' &&
        _list(values['adb_nftdevallow']).isNotEmpty) {
      throw StateError(
        'Review disabled interface exclusions in LuCI before enabling device exclusions.',
      );
    }
    if (macs.isEmpty && values.containsKey('adb_nftmacallow')) {
      _data(
        await call('uci', 'delete', {
          'config': 'adblock',
          'section': section,
          'option': 'adb_nftmacallow',
        }),
      );
    }
    _data(
      await call('uci', 'set', {
        'config': 'adblock',
        'section': section,
        'values': {
          'adb_nftallow': macs.isNotEmpty || keepInterfaces ? '1' : '0',
          if (macs.isNotEmpty)
            'adb_nftmacallow': (macs.map((mac) => mac.toLowerCase()).toList()
              ..sort()),
          'adb_allowdnsv4': v4,
          'adb_allowdnsv6': v6,
        },
      }),
    );
    _data(await call('uci', 'commit', {'config': 'adblock'}));
    // Upstream leaves existing nft rules alone on reload; restart is required.
    await _exec('/etc/init.d/adblock restart');
  }
}
