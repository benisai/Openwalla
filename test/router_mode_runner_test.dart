import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openwalla/models/router_mode.dart';

void main() {
  late Directory root;
  late Map<String, String> env;
  late String originalNetwork;
  late String originalDhcp;
  final helper = File(
    'openwrt-setup/files/openwalla-router-mode.sh',
  ).absolute.path;
  const id = '11111111-2222-4333-8444-555555555555';
  const nextId = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
  Future<ProcessResult> run(List<String> args) =>
      Process.run('/bin/sh', [helper, ...args], environment: env);
  Future<void> success(List<String> args) async {
    final result = await run(args);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
  }

  Future<RouterModeStatus> status() async {
    final result = await run(['status']);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return RouterModeStatus.parse('${result.stdout}');
  }

  Future<Map<String, dynamic>> config(String name) async =>
      jsonDecode(await File('${root.path}/config/$name').readAsString())
          as Map<String, dynamic>;
  Future<void> executable(String name, String source) async {
    final file = File('${root.path}/bin/$name');
    await file.writeAsString('#!/bin/sh\n$source\n');
    await Process.run('chmod', ['+x', file.path]);
  }

  Future<void> prepare([String transaction = id, String target = 'ap']) =>
      success([
        'prepare',
        transaction,
        target,
        if (target == 'ap') ...['192.168.8.2', '255.255.255.0', '192.168.8.1'],
      ]);
  Future<void> unchanged() async {
    expect(
      await File('${root.path}/config/network').readAsString(),
      originalNetwork,
    );
    expect(await File('${root.path}/config/dhcp').readAsString(), originalDhcp);
    expect(File('${root.path}/config/.staged-network').existsSync(), false);
    expect(File('${root.path}/config/.staged-dhcp').existsSync(), false);
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('router-mode-');
    for (final dir in [
      'bin',
      'config',
      'sys/wan/device',
      'sys/br-lan/brif',
      'run',
    ]) {
      await Directory('${root.path}/$dir').create(recursive: true);
    }
    await File('${root.path}/sys/wan/type').writeAsString('1\n');
    await File(
      '${root.path}/sys/br-lan/address',
    ).writeAsString('02:11:22:33:44:55\n');
    await File('${root.path}/uptime').writeAsString('1000.00 1000.00\n');
    await File('${root.path}/boot').writeAsString('test-boot\n');
    originalNetwork = jsonEncode({
      'loopback': {
        '.type': 'interface',
        'proto': 'static',
        'ipaddr': '127.0.0.1',
      },
      'lan': {
        '.type': 'interface',
        'device': 'br-lan',
        'proto': 'static',
        'ipaddr': '192.168.1.1',
        'netmask': '255.255.255.0',
      },
      'lan_bridge': {
        '.type': 'device',
        'name': 'br-lan',
        'type': 'bridge',
        'ports': ['lan1', 'lan2'],
      },
      'wan': {'.type': 'interface', 'device': 'wan', 'proto': 'dhcp'},
      'wan6': {'.type': 'interface', 'device': '@wan', 'proto': 'dhcpv6'},
    });
    originalDhcp = jsonEncode({
      'lan': {
        '.type': 'dhcp',
        'interface': 'lan',
        'ignore': '0',
        'ra': 'server',
        'dhcpv6': 'server',
        'start': '100',
        'limit': '100',
      },
    });
    await File('${root.path}/config/network').writeAsString(originalNetwork);
    await File('${root.path}/config/dhcp').writeAsString(originalDhcp);
    await File('${root.path}/config/wireless').writeAsString(
      jsonEncode({
        'ap': {
          '.type': 'wifi-iface',
          'mode': 'ap',
          'ssid': 'Home',
          'key': 'wifi passwords untouched',
        },
      }),
    );
    env = {
      'PATH': '${root.path}/bin:/usr/bin:/bin:/usr/sbin:/sbin',
      'OPENWALLA_MODE_CONFIG': '${root.path}/config',
      'OPENWALLA_MODE_STATE': '${root.path}/state',
      'OPENWALLA_MODE_SYS': '${root.path}/sys',
      'OPENWALLA_MODE_UPTIME': '${root.path}/uptime',
      'OPENWALLA_MODE_BOOT_ID': '${root.path}/boot',
      'OPENWALLA_RUNTIME_DIR': '${root.path}/run',
      'OPENWALLA_MODE_INIT': '${root.path}/bin/guard',
      'OPENWALLA_MODE_SELF': '${root.path}/bin/helper',
      'OPENWALLA_MODE_NETWORK': '${root.path}/bin/network',
      'OPENWALLA_MODE_DNS': '${root.path}/bin/dns',
      'OPENWALLA_MODE_ODHCP': '${root.path}/bin/odhcp',
      'MODE_TEST_ROOT': root.path,
      'MODE_TEST_PID': '$pid',
    };
    final uciFixture = File('test/support/router_mode_uci.pl').absolute.path;
    await executable('uci', 'exec /usr/bin/perl "$uciFixture" "\$@"');
    await executable('sync', 'exit 0');
    await executable('timeout', 'shift; exec "\$@"');
    await executable('helper', 'exec /bin/sh "$helper" "\$@"');
    await executable('flock', r'''[ "$1" != -u ] || exit 0
exec /usr/bin/perl -e 'use Fcntl qw(LOCK_EX LOCK_NB); open(my $f, ">&=9") or exit 1; flock($f,LOCK_EX|LOCK_NB) or exit 1;'
''');
    await executable('guard', r'''START=18
echo "guard $*" >>"$MODE_TEST_ROOT/log"
if [ "$1" = restart ] && [ ! -f "$MODE_TEST_ROOT/no-guard-ready" ]; then echo "$MODE_TEST_PID" >"$OPENWALLA_MODE_STATE/pending/guard-pid"; fi
[ ! -e "$MODE_TEST_ROOT/fail-guard" ]
''');
    await executable('network', r'''START=20
if [ -f "$MODE_TEST_ROOT/fail-network" ]; then rm "$MODE_TEST_ROOT/fail-network"; exit 1; fi
ports="$(uci -c "$OPENWALLA_MODE_CONFIG" get network.lan_bridge.ports)"
case " $ports " in
  *" wan "*) touch "$OPENWALLA_MODE_SYS/br-lan/brif/wan";;
  *) rm -f "$OPENWALLA_MODE_SYS/br-lan/brif/wan";;
esac
echo "network|$(uci -c "$OPENWALLA_MODE_CONFIG" get dhcp.lan.ignore)|$ports" >>"$MODE_TEST_ROOT/log"
''');
    for (final service in ['dns', 'odhcp']) {
      await executable(
        service,
        'START=19\nif [ "\$1" = running ]; then [ ! -f "\$MODE_TEST_ROOT/no-$service-running" ]; exit \$?; fi\n'
        'echo "$service|\$(uci -c "\$OPENWALLA_MODE_CONFIG" get dhcp.lan.ignore)|\$1" >>"\$MODE_TEST_ROOT/log"',
      );
    }
    await executable(
      'ip',
      r'''echo "    inet $(uci -c "$OPENWALLA_MODE_CONFIG" get network.lan.ipaddr)/24 scope global br-lan"''',
    );
  });
  tearDown(() => root.delete(recursive: true));

  test(
    'status is read-only; invalid addresses and missing guard never change networking',
    () async {
      expect((await status()).apSupported, true);
      for (final ip in [
        '999.999.999.999',
        '192.168.8',
        '192.168.8.0',
        '192.168.8.255',
        '192.168.8.1',
      ]) {
        expect(
          (await run([
            'prepare',
            id,
            'ap',
            ip,
            '255.255.255.0',
            '192.168.8.1',
          ])).exitCode,
          isNot(0),
        );
        await unchanged();
      }
      await File('${root.path}/fail-guard').writeAsString('1');
      expect((await status()).apSupported, false);
      expect(
        (await run([
          'prepare',
          id,
          'ap',
          '192.168.8.2',
          '255.255.255.0',
          '192.168.8.1',
        ])).exitCode,
        isNot(0),
      );
      await unchanged();
    },
  );

  test('missing guard readiness leaves networking unchanged', () async {
    await File('${root.path}/no-guard-ready').writeAsString('1');
    final result = await run([
      'prepare',
      id,
      'ap',
      '192.168.8.2',
      '255.255.255.0',
      '192.168.8.1',
    ]);
    expect(result.exitCode, isNot(0));
    expect('${result.stderr}', contains('Recovery guard did not start'));
    await unchanged();
    expect(Directory('${root.path}/state/pending').existsSync(), false);
  });

  test(
    'conflicting upstream subnet blocks restoring saved Router LAN',
    () async {
      await prepare();
      await success(['_apply', id]);
      await success(['confirm', id]);
      final network = await config('network');
      network['lan']['gateway'] = '192.168.1.254';
      final modifiedNetwork = jsonEncode(network);
      await File('${root.path}/config/network').writeAsString(modifiedNetwork);
      final result = await run(['prepare', nextId, 'router']);
      expect(result.exitCode, isNot(0));
      expect(
        '${result.stderr}',
        contains('conflicts with the current upstream'),
      );
      expect(
        await File('${root.path}/config/network').readAsString(),
        modifiedNetwork,
      );
      expect(Directory('${root.path}/state/pending').existsSync(), false);
      expect((await config('dhcp'))['lan']['ignore'], '1');
    },
  );

  test(
    'confirmed AP and Router round trip restores exact configuration and preserves Wi-Fi',
    () async {
      await prepare();
      expect((await run(['confirm', id])).exitCode, isNot(0));
      await success(['_apply', id]);
      final active = await status();
      expect(active.ready, true);
      final network = await config('network');
      expect(network['wan']['proto'], 'none');
      expect(network['lan_bridge']['ports'], contains('wan'));
      expect(network['lan_bridge']['macaddr'], '02:11:22:33:44:55');
      expect((await config('dhcp'))['lan']['ra'], 'disabled');
      await success(['confirm', id]);
      await success(['confirm', id]);
      expect((await status()).canRestoreRouter, true);
      await prepare(nextId, 'router');
      await success(['_apply', nextId]);
      await success(['confirm', nextId]);
      await unchanged();
      expect((await status()).mode, RouterOperatingMode.router);
      expect(
        (await config('wireless'))['ap']['key'],
        'wifi passwords untouched',
      );
      final log = await File('${root.path}/log').readAsString();
      expect(
        log.indexOf('dns|1'),
        lessThan(log.indexOf('network|1|lan1 lan2 wan')),
      );
      expect(
        log.lastIndexOf('network|1|lan1 lan2'),
        lessThan(log.lastIndexOf('dns|0')),
      );
    },
  );

  test(
    'expired confirmation is rejected and router-side watchdog restores Router without the app',
    () async {
      await prepare();
      await success(['_apply', id]);
      await File('${root.path}/uptime').writeAsString('1181.00 1000.00\n');
      expect((await run(['confirm', id])).exitCode, isNot(0));
      await success(['watch']);
      await unchanged();
      expect((await status()).lastResult, 'rolled_back');
    },
  );

  test(
    'interrupted AP transition rolls back at boot before any network service starts',
    () async {
      await prepare();
      await success(['_apply', id]);
      await File('${root.path}/log').writeAsString('');
      await File('${root.path}/boot').writeAsString('next-boot\n');
      await success(['recover-boot']);
      await unchanged();
      expect(await File('${root.path}/log').readAsString(), '');
    },
  );

  test(
    'failed return to Router restores AP with DHCP disabled before upstream is bridged',
    () async {
      await prepare();
      await success(['_apply', id]);
      await success(['confirm', id]);
      await prepare(nextId, 'router');
      await success(['_apply', nextId]);
      await File('${root.path}/log').writeAsString('');
      await File('${root.path}/uptime').writeAsString('1181.00 1000.00\n');
      await success(['watch']);
      expect((await status()).mode, RouterOperatingMode.accessPoint);
      expect((await config('dhcp'))['lan']['ignore'], '1');
      final log = await File('${root.path}/log').readAsString();
      expect(
        log.indexOf('dns|1'),
        lessThan(log.indexOf('network|1|lan1 lan2 wan')),
      );
      expect((await status()).canRestoreRouter, true);
    },
  );

  test(
    'worker failure restores committed files and uncommitted deltas',
    () async {
      await prepare();
      await File(
        '${root.path}/config/fail-set',
      ).writeAsString('network.lan.gateway\n');
      await success(['worker']);
      await unchanged();
      expect((await status()).lastResult, 'rolled_back');
    },
  );

  test('complex networks and wrong transaction IDs fail safely', () async {
    final network = await config('network');
    network['guest'] = {'.type': 'interface', 'proto': 'static'};
    await File(
      '${root.path}/config/network',
    ).writeAsString(jsonEncode(network));
    expect((await status()).apSupported, false);
    await File('${root.path}/config/network').writeAsString(originalNetwork);
    await prepare();
    expect((await run(['_apply', nextId])).exitCode, isNot(0));
    expect((await run(['revert', nextId])).exitCode, isNot(0));
    await success(['revert', id]);
    await unchanged();
  });

  test(
    'failed rollback leaves recovery armed and never starts DHCP before isolation',
    () async {
      await prepare();
      await success(['_apply', id]);
      await File('${root.path}/fail-network').writeAsString('1');
      expect((await run(['revert', id])).exitCode, isNot(0));
      expect(Directory('${root.path}/state/pending').existsSync(), true);
      expect((await config('dhcp'))['lan']['ignore'], '1');
      await success(['revert', id]);
      await unchanged();
    },
  );

  test(
    'stopped DNS services are not accidentally started by mode switching',
    () async {
      await File('${root.path}/no-dns-running').writeAsString('1');
      await prepare();
      await success(['_apply', id]);
      await success(['confirm', id]);
      await prepare(nextId, 'router');
      await success(['_apply', nextId]);
      await success(['confirm', nextId]);
      final log = await File('${root.path}/log').readAsString();
      expect(log, contains('dns|1|stop'));
      expect(log, contains('dns|0|stop'));
      expect(log, isNot(contains('dns|0|restart')));
      await unchanged();
    },
  );
}
