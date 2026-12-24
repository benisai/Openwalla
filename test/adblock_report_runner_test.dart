import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

// Real Ethernet/IP/UDP and TCP DNS fixtures are decoded by the system tcpdump.
List<int> _u16(int value) => [value >> 8 & 255, value & 255];
List<int> _name(String value) => [
  for (final label in value.split('.')) ...[label.length, ...label.codeUnits],
  0,
];
List<int> _packet(
  int id,
  String domain, {
  bool reply = false,
  String outcome = 'allowed',
  bool ipv6 = false,
  bool tcp = false,
  int client = 20,
}) {
  final type = ipv6 ? 28 : 1;
  final dns = [
    ..._u16(id),
    ..._u16(
      reply
          ? (outcome == 'blocked'
                ? 0x8183
                : outcome == 'failed'
                ? 0x8182
                : 0x8180)
          : 0x100,
    ),
    0,
    1,
    0,
    reply && outcome == 'allowed' ? 1 : 0,
    0,
    0,
    0,
    0,
    ..._name(domain),
    ..._u16(type),
    0,
    1,
    if (reply && outcome == 'allowed') ...[
      0xc0,
      0x0c,
      ..._u16(type),
      0,
      1,
      0,
      0,
      0,
      60,
      ..._u16(ipv6 ? 16 : 4),
      if (ipv6) ...[
        0x20,
        1,
        0x0d,
        0xb8,
        ...List.filled(11, 0),
        2,
      ] else ...[
        1,
        2,
        3,
        4,
      ],
    ],
  ];
  final payload = tcp ? [..._u16(dns.length), ...dns] : dns;
  final transport = [
    ..._u16(reply ? 53 : 5000),
    ..._u16(reply ? 5000 : 53),
    if (tcp) ...[
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      1,
      0x50,
      0x18,
      0xff,
      0xff,
      0,
      0,
      0,
      0,
    ] else ...[
      ..._u16(8 + dns.length),
      0,
      0,
    ],
    ...payload,
  ];
  final source = ipv6
      ? [0x20, 1, 0x0d, 0xb8, ...List.filled(11, 0), reply ? 1 : client]
      : [192, 168, 1, reply ? 1 : client];
  final dest = ipv6
      ? [0x20, 1, 0x0d, 0xb8, ...List.filled(11, 0), reply ? client : 1]
      : [192, 168, 1, reply ? client : 1];
  final ip = ipv6
      ? [
          0x60,
          0,
          0,
          0,
          ..._u16(transport.length),
          tcp ? 6 : 17,
          64,
          ...source,
          ...dest,
        ]
      : [
          0x45,
          0,
          ..._u16(20 + transport.length),
          0,
          0,
          0,
          0,
          64,
          tcp ? 6 : 17,
          0,
          0,
          ...source,
          ...dest,
        ];
  return [
    ...List.filled(12, 0),
    ..._u16(ipv6 ? 0x86dd : 0x0800),
    ...ip,
    ...transport,
  ];
}

void main() {
  late Directory root;
  late Map<String, String> env;
  late String db;
  late int now;
  final helper = File(
    'openwrt-setup/files/openwalla-adblock-reports.sh',
  ).absolute.path;
  final parser = File(
    'openwrt-setup/files/openwalla-adblock-reports.awk',
  ).absolute.path;
  Future<ProcessResult> run(List<String> args) =>
      Process.run('/bin/sh', [helper, ...args], environment: env);
  Future<String> sql(String query) async {
    final result = await Process.run('/usr/bin/sqlite3', [
      '-noheader',
      '-list',
      db,
      query,
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return '${result.stdout}'.trim();
  }

  Future<void> config(String key, String value) =>
      File('${root.path}/config/$key').writeAsString(value);
  Future<void> pcap(
    String name,
    List<(int, List<int>)> records, {
    bool partial = false,
  }) async {
    final builder = BytesBuilder();
    final header = ByteData(24)
      ..setUint32(0, 0xa1b2c3d4, Endian.little)
      ..setUint16(4, 2, Endian.little)
      ..setUint16(6, 4, Endian.little)
      ..setUint32(16, 262144, Endian.little)
      ..setUint32(20, 1, Endian.little);
    builder.add(header.buffer.asUint8List());
    for (final record in records) {
      final h = ByteData(16)
        ..setUint32(0, now, Endian.little)
        ..setUint32(4, record.$1, Endian.little)
        ..setUint32(8, record.$2.length, Endian.little)
        ..setUint32(12, record.$2.length, Endian.little);
      builder.add(h.buffer.asUint8List());
      builder.add(record.$2);
    }
    if (partial) builder.add([0, 0]);
    await File('${root.path}/captures/$name').writeAsBytes(builder.takeBytes());
  }

  Future<void> collected() async {
    final result = await run(['collect']);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('adblock-pcap-');
    for (final directory in ['bin', 'config', 'captures']) {
      await Directory('${root.path}/$directory').create();
    }
    db = '${root.path}/report.sqlite';
    now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    env = {
      'PATH': '${root.path}/bin:/usr/sbin:/usr/bin:/bin',
      'FAKE_CONFIG': '${root.path}/config',
      'SERVICE_LOG': '${root.path}/services',
      'OPENWALLA_ADBLOCK_INIT': '${root.path}/bin/reports',
      'OPENWALLA_ADBLOCK_SERVICE': '${root.path}/bin/adblock',
      'OPENWALLA_DNSMASQ_INIT': '${root.path}/bin/dnsmasq',
      'OPENWALLA_ADBLOCK_PARSER': parser,
      'OPENWALLA_DNSMASQ_HELPER': File(
        'openwrt-setup/files/openwalla-adblock-dnsmasq.sh',
      ).absolute.path,
      'OPENWALLA_DNSMASQ_PARSER': File(
        'openwrt-setup/files/openwalla-adblock-dnsmasq.awk',
      ).absolute.path,
      'OPENWALLA_DNS_LOG': '${root.path}/dnsmasq.log',
      'OPENWALLA_ADBLOCK_RULES': '${root.path}/adb_list.overall',
      'OPENWALLA_BOOT_ID': 'test-boot',
      'OPENWALLA_RUNTIME_DIR': root.path,
      'OPENWALLA_DHCP_LEASES': '${root.path}/leases',
    };
    await File('${root.path}/bin/uci').writeAsString(r'''#!/bin/sh
while [ "$1" = -q ] || [ "$1" = -X ]; do shift; done
action="$1"; shift
case "$action" in
 show) [ "$1" != 'dhcp.@dnsmasq[0]' ] || echo 'dhcp.cfg1=dnsmasq';;
 get) cat "$FAKE_CONFIG/$1" 2>/dev/null;;
 set) key="${1%%=*}"; value="${1#*=}"; printf '%s\n' "$value" >"$FAKE_CONFIG/$key";;
 delete) rm -f "$FAKE_CONFIG/$1";;
 commit) exit 0;;
 *) exit 1;;
esac
''');
    // macOS has no flock CLI. Its kernel lock on the inherited descriptor survives
    // this Perl child and remains held by the importing shell until it exits.
    await File('${root.path}/bin/flock').writeAsString(
      "#!/bin/sh\nexec /usr/bin/perl -e 'use Fcntl qw(LOCK_EX LOCK_NB); open(my \$f, \">&=9\") or exit 1; flock(\$f,LOCK_EX|LOCK_NB) or exit 1;'\n",
    );
    for (final service in ['reports', 'adblock', 'dnsmasq']) {
      await File('${root.path}/bin/$service').writeAsString(
        '#!/bin/sh\nprintf "%s %s\\n" "$service" "\$*" >>"\$SERVICE_LOG"\n'
        'if [ -f "\$FAKE_CONFIG/fail-$service" ]; then rm "\$FAKE_CONFIG/fail-$service"; exit 1; fi\n',
      );
    }
    await File('${root.path}/bin/date').writeAsString(
      Platform.isMacOS
          ? '#!/bin/sh\nif [ "\$1" = -d ]; then exec /bin/date -j -f "%Y-%m-%d %H:%M:%S" "\$2" +%s; fi\nexec /bin/date "\$@"\n'
          : '#!/bin/sh\nexec /bin/date "\$@"\n',
    );
    await Process.run('chmod', ['+x', '${root.path}/bin/date']);
    for (final file in ['uci', 'flock', 'reports', 'adblock', 'dnsmasq']) {
      await Process.run('chmod', ['+x', '${root.path}/bin/$file']);
    }
    await config('openwalla.adblock_reports.db_path', db);
    await config('adblock.global.adb_enabled', '1');
    await config('adblock.global.adb_dns', 'dnsmasq');
    await config('adblock.global.adb_report', '1');
    await config('adblock.global.adb_reportdir', '${root.path}/captures');
    await File('${root.path}/leases').writeAsString(
      '0 aa:bb:cc:dd:ee:ff 192.168.1.20 Pixel *\n0 aa:bb:cc:dd:ee:ff 2001:db8::14 Pixel *\n',
    );
    expect((await run(['init-db'])).exitCode, 0);
  });
  tearDown(() => root.delete(recursive: true));

  Future<String> dnsLines(List<String> messages) async {
    final time = await Process.run('/bin/date', ['+%b %e %H:%M:%S']);
    return messages
        .map((m) => '${time.stdout.toString().trimRight()} dnsmasq[123]: $m\n')
        .join();
  }

  Future<void> dnsBackend() async {
    await File(
      '${root.path}/adb_list.overall',
    ).writeAsString('local=/ads.test/track.test/\nlocal=/safe.ads.test/#\n');
    final result = await run(['set-backend', 'dnsmasq']);
    expect(result.exitCode, 0, reason: '${result.stderr}');
  }

  test(
    'dnsmasq incremental import correlates replies and checks active block rules',
    () async {
      await config('openwalla.adblock_reports.enabled', '1');
      await dnsBackend();
      final log = File('${root.path}/dnsmasq.log');
      await log.writeAsString(
        await dnsLines([
          '1 192.168.1.20/5000 query[A] github.com from 192.168.1.20',
          '2 192.168.1.20/5001 query[AAAA] sub.ads.test from 192.168.1.20',
          '1 192.168.1.20/5000 reply github.com is 1.2.3.4',
          '2 192.168.1.20/5001 config sub.ads.test is NXDOMAIN',
          '3 192.168.1.20/5002 query[A] missing.test from 192.168.1.20',
          '3 192.168.1.20/5002 reply missing.test is NXDOMAIN',
          '4 192.168.1.20/5003 query[A] safe.ads.test from 192.168.1.20',
          '4 192.168.1.20/5003 reply safe.ads.test is 2.3.4.5',
          '5 192.168.1.20/5004 query[A] failed.test from 192.168.1.20',
          '5 192.168.1.20/5004 reply failed.test is SERVFAIL',
          '6 192.168.1.20/5005 query[A] cached.test from 192.168.1.20',
          '6 192.168.1.20/5005 cached cached.test is 4.3.2.1',
        ]),
      );
      await collected();
      expect(
        await sql(
          'SELECT domain,outcome,matched_rule FROM events ORDER BY id;',
        ),
        'github.com|allowed|\nsub.ads.test|blocked|ads.test\nsafe.ads.test|allowed|\ncached.test|allowed|',
      );
      expect(
        await sql("SELECT count(*) FROM events WHERE device_name='Pixel';"),
        '4',
      );
      await collected();
      expect(await sql('SELECT count(*) FROM events;'), '4');
      await log.writeAsString(
        await dnsLines([
          '7 2001:db8::14/5006 query[AAAA] ipv6.test from 2001:db8::14',
        ]),
        mode: FileMode.append,
      );
      await collected();
      expect(await sql('SELECT count(*) FROM dnsmasq_pending;'), '1');
      await log.writeAsString(
        await dnsLines(['7 2001:db8::14/5006 reply ipv6.test is 2001:db8::1']),
        mode: FileMode.append,
      );
      await collected();
      expect(await sql('SELECT count(*) FROM events;'), '5');
      expect(await sql('SELECT count(*) FROM dnsmasq_pending;'), '0');
      expect(
        '${(await run(['query', '--backend-info', '1'])).stdout}',
        contains('B|dnsmasq'),
      );
    },
  );

  test(
    'dnsmasq partial lines and failed transactions retry without losing cursor',
    () async {
      await config('openwalla.adblock_reports.enabled', '1');
      await dnsBackend();
      final log = File('${root.path}/dnsmasq.log');
      final text = await dnsLines([
        '1 192.168.1.20/5000 query[A] github.com from 192.168.1.20',
        '1 192.168.1.20/5000 reply github.com is 1.2.3.4',
      ]);
      await log.writeAsString(text.substring(0, text.length - 1));
      await collected();
      expect(await sql('SELECT count(*) FROM events;'), '0');
      await log.writeAsString('\n', mode: FileMode.append);
      await sql(
        "CREATE TRIGGER reject_import BEFORE INSERT ON events BEGIN SELECT RAISE(ABORT,'injected failure'); END;",
      );
      expect((await run(['collect'])).exitCode, isNot(0));
      await sql('DROP TRIGGER reject_import;');
      await collected();
      expect(await sql('SELECT count(*) FROM events;'), '1');
      await log.rename('${root.path}/dnsmasq.log.1');
      await log.writeAsString(
        await dnsLines([
          '2 192.168.1.20/5001 query[A] next.test from 192.168.1.20',
          '2 192.168.1.20/5001 reply next.test is 1.2.3.4',
        ]),
      );
      await collected();
      expect(await sql('SELECT count(*) FROM events;'), '2');
    },
  );

  test(
    'backend round trip preserves history and restores prior DNS settings',
    () async {
      await sql(
        "INSERT INTO events(timestamp,client_ip,domain,qtype,matched_rule,event_key,outcome) VALUES($now,'192.168.1.20','old.test','A','','pcap:existing','allowed');",
      );
      final capture = File('${root.path}/captures/adb_report.pcap0');
      await capture.writeAsString('native capture retained');
      await config('openwalla.adblock_reports.enabled', '1');
      await config('dhcp.cfg1.logqueries', '0');
      await config('dhcp.cfg1.logfacility', '/tmp/user-dns.log');
      await dnsBackend();
      expect(
        await File(
          '${root.path}/config/adblock.global.adb_report',
        ).readAsString(),
        '0\n',
      );
      final result = await run(['set-backend', 'tcpdump']);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(
        await File(
          '${root.path}/config/adblock.global.adb_report',
        ).readAsString(),
        '1\n',
      );
      expect(
        await File('${root.path}/config/dhcp.cfg1.logqueries').readAsString(),
        '0\n',
      );
      expect(
        await File('${root.path}/config/dhcp.cfg1.logfacility').readAsString(),
        '/tmp/user-dns.log\n',
      );
      expect(
        File(
          '${root.path}/config/openwalla.adblock_reports.dnsmasq_owner',
        ).existsSync(),
        false,
      );
      expect(await sql('SELECT domain FROM events;'), 'old.test');
      expect(await capture.readAsString(), 'native capture retained');
      expect((await run(['set-backend', 'invalid'])).exitCode, isNot(0));
    },
  );

  test(
    'dnsmasq ignores external NXDOMAIN and follows blocked CNAME targets',
    () async {
      await config('openwalla.adblock_reports.enabled', '1');
      await dnsBackend();
      await File('${root.path}/dnsmasq.log').writeAsString(
        await dnsLines([
          '1 192.168.1.20/5000 query[A] original.test from 192.168.1.20',
          '1 192.168.1.20/5000 validation original.test is SECURE',
          '1 192.168.1.20/5000 reply original.test is <CNAME>',
          '1 192.168.1.20/5000 config sub.track.test is NXDOMAIN',
          '2 192.168.1.20/5001 query[A] safe.ads.test from 192.168.1.20',
          '2 192.168.1.20/5001 config safe.ads.test is NXDOMAIN',
          '3 192.168.1.20/5002 query[A] ads.test from 192.168.1.20',
          '3 192.168.1.20/5002 reply ads.test is NXDOMAIN',
        ]),
      );
      await collected();
      expect(
        await sql('SELECT domain,outcome,matched_rule FROM events;'),
        'original.test|blocked|track.test',
      );
      await File('${root.path}/adb_list.overall').delete();
      expect((await run(['collect'])).exitCode, isNot(0));
    },
  );

  test(
    'dnsmasq setup failure restores owned settings and supports retry',
    () async {
      await config('openwalla.adblock_reports.enabled', '1');
      await config('dhcp.cfg1.logfacility', '/tmp/user.log');
      await config('fail-dnsmasq', '1');
      final failed = await run(['set-backend', 'dnsmasq']);
      expect(failed.exitCode, isNot(0));
      expect(
        await File('${root.path}/config/dhcp.cfg1.logfacility').readAsString(),
        '/tmp/user.log\n',
      );
      expect(
        await File(
          '${root.path}/config/adblock.global.adb_report',
        ).readAsString(),
        '1\n',
      );
      expect(
        File(
          '${root.path}/config/openwalla.adblock_reports.dnsmasq_owner',
        ).existsSync(),
        false,
      );
      await dnsBackend();
      expect((await run(['configure', '0'])).exitCode, 0);
      expect(
        await File('${root.path}/config/dhcp.cfg1.logfacility').readAsString(),
        '/tmp/user.log\n',
      );
      expect(
        await File(
          '${root.path}/config/adblock.global.adb_report',
        ).readAsString(),
        '1\n',
      );
    },
  );

  test('dnsmasq rotation and pruning do not reinsert consumed queries', () async {
    await config('openwalla.adblock_reports.enabled', '1');
    await config('openwalla.adblock_reports.retention_rows', '1');
    await File(
      '${root.path}/bin/killall',
    ).writeAsString('#!/bin/sh\necho "killall \$*" >>"\$SERVICE_LOG"\n');
    await Process.run('chmod', ['+x', '${root.path}/bin/killall']);
    await dnsBackend();
    final log = File('${root.path}/dnsmasq.log');
    await log.writeAsString(
      '${List.filled(11000, List.filled(100, 'x').join()).join('\n')}\n${await dnsLines(['1 192.168.1.20/5000 query[A] first.test from 192.168.1.20', '1 192.168.1.20/5000 reply first.test is 1.2.3.4'])}',
    );
    await collected();
    expect(File('${root.path}/dnsmasq.log.1').existsSync(), true);
    expect(await log.length(), 0);
    expect(
      await File('${root.path}/services').readAsString(),
      isNot(contains('killall -USR2 dnsmasq')),
    );
    await log.writeAsString(
      await dnsLines([
        '2 192.168.1.20/5001 query[A] second.test from 192.168.1.20',
        '2 192.168.1.20/5001 reply second.test is 1.2.3.4',
      ]),
    );
    await collected();
    expect(await sql('SELECT domain FROM events;'), 'second.test');
    final id = await sql('SELECT id FROM events;');
    await collected();
    expect(await sql('SELECT id FROM events;'), id);
  });

  test(
    'imports real UDP/TCP/IPv6 allowed and blocked traffic, skipping failures',
    () async {
      await pcap('adb_report.pcap0', [
        (100, _packet(1, 'github.com')),
        (200, _packet(2, 'ads.test')),
        (300, _packet(2, 'ads.test', reply: true, outcome: 'blocked')),
        (400, _packet(1, 'github.com', reply: true)),
        (500, _packet(3, 'failed.test')),
        (600, _packet(3, 'failed.test', reply: true, outcome: 'failed')),
        (700, _packet(4, 'v6.test', ipv6: true)),
        (800, _packet(4, 'v6.test', ipv6: true, reply: true)),
        (900, _packet(5, 'tcp.test', tcp: true)),
        (1000, _packet(5, 'tcp.test', tcp: true, reply: true)),
      ]);
      await collected();
      expect(
        await sql('SELECT domain,outcome FROM events ORDER BY id;'),
        'ads.test|blocked\ngithub.com|allowed\nv6.test|allowed\ntcp.test|allowed',
      );
      expect(
        await sql("SELECT count(*) FROM events WHERE device_name='Pixel';"),
        '4',
      );
      await collected();
      expect(await sql('SELECT count(*) FROM events;'), '4');
    },
  );

  test(
    'joins query/response across rotated files and imports beyond 50 rows',
    () async {
      final queries = <(int, List<int>)>[];
      final replies = <(int, List<int>)>[];
      for (var i = 1; i <= 80; i++) {
        queries.add((i, _packet(i, 'host$i.test')));
        replies.add((1000 + i, _packet(i, 'host$i.test', reply: true)));
      }
      await pcap('adb_report.pcap4', queries);
      await pcap('adb_report.pcap0', replies);
      await collected();
      expect(await sql('SELECT count(*) FROM events;'), '80');
      await File(
        '${root.path}/captures/adb_report.pcap4',
      ).rename('${root.path}/captures/adb_report.pcap2');
      await collected();
      expect(await sql('SELECT count(*) FROM events;'), '80');
    },
  );

  test(
    'pruned rows are not resurrected by overlapping capture snapshots',
    () async {
      await config('openwalla.adblock_reports.retention_rows', '1');
      await pcap('adb_report.pcap0', [
        (1, _packet(1, 'a.test')),
        (2, _packet(1, 'a.test', reply: true)),
        (3, _packet(2, 'b.test')),
        (4, _packet(2, 'b.test', reply: true)),
      ]);
      await collected();
      final id = await sql('SELECT id FROM events;');
      await collected();
      expect(await sql('SELECT id FROM events;'), id);
      expect(await sql('SELECT domain FROM events;'), 'b.test');
    },
  );

  test(
    'truncated live tail retries later; corrupt snapshots do not advance progress',
    () async {
      final records = [
        (1, _packet(1, 'a.test')),
        (2, _packet(1, 'a.test', reply: true)),
      ];
      await pcap('adb_report.pcap0', records, partial: true);
      await collected();
      expect(await sql('SELECT count(*) FROM events;'), '1');
      final mark = await sql(
        "SELECT value FROM metadata WHERE key='capture_watermark';",
      );
      await File(
        '${root.path}/captures/adb_report.pcap0',
      ).writeAsString('not a capture');
      expect((await run(['collect'])).exitCode, isNot(0));
      expect(
        await sql("SELECT value FROM metadata WHERE key='capture_watermark';"),
        mark,
      );
      await pcap('adb_report.pcap0', [
        ...records,
        (3, _packet(2, 'b.test')),
        (4, _packet(2, 'b.test', reply: true)),
      ]);
      await collected();
      expect(await sql('SELECT count(*) FROM events;'), '2');
    },
  );

  test(
    'missing capture, disabled native capture and oversized ring fail safely',
    () async {
      expect((await run(['collect'])).exitCode, isNot(0));
      await config('adblock.global.adb_report', '0');
      expect((await run(['collect'])).exitCode, isNot(0));
      await config('adblock.global.adb_report', '1');
      await config('openwalla.adblock_reports.max_snapshot_mb', '1');
      await File(
        '${root.path}/captures/adb_report.pcap0',
      ).writeAsBytes(List.filled(1048577, 0));
      expect((await run(['collect'])).exitCode, isNot(0));
      expect(await sql('SELECT count(*) FROM events;'), '0');
      expect(
        root.listSync().where(
          (file) => file.path.contains('.adblock-reports.'),
        ),
        isEmpty,
      );
    },
  );

  test(
    'native LuCI output and captures remain untouched; query search/pagination stays valid',
    () async {
      final native = File('${root.path}/captures/adb_report.jsn');
      await native.writeAsString('LuCI snapshot');
      await pcap('adb_report.pcap0', [
        (1, _packet(1, 'a.test')),
        (2, _packet(1, 'a.test', reply: true)),
      ]);
      final before = await File(
        '${root.path}/captures/adb_report.pcap0',
      ).readAsBytes();
      await collected();
      expect(await native.readAsString(), 'LuCI snapshot');
      expect(
        await File('${root.path}/captures/adb_report.pcap0').readAsBytes(),
        before,
      );
      final result = await run(['query', '--search', 'Pixel', '--limit', '1']);
      expect('${result.stdout}', contains('S|1|1|'));
      expect('${result.stdout}', contains('P|60'));
      expect('${result.stdout}', contains('|A||allowed'));
      final escaped = await run([
        'query',
        '--search',
        "' OR 1=1; DROP TABLE events; --",
      ]);
      expect(escaped.exitCode, 0);
      expect(await sql('SELECT count(*) FROM events;'), '1');
      expect(
        (await run(['query', '--before', '1;DELETE FROM events'])).exitCode,
        isNot(0),
      );
    },
  );

  test(
    'configure restores previous log ownership, enables native once, and disabling importer leaves native enabled',
    () async {
      await config('adblock.global.adb_report', '0');
      await config('openwalla.adblock_reports.logging_section', 'cfg1');
      await config(
        'openwalla.adblock_reports.previous_logqueries',
        '__unset__',
      );
      await config('dhcp.cfg1.logqueries', '1');
      expect((await run(['configure', '1'])).exitCode, 0);
      expect(
        File('${root.path}/config/dhcp.cfg1.logqueries').existsSync(),
        isFalse,
      );
      expect(
        await File(
          '${root.path}/config/adblock.global.adb_report',
        ).readAsString(),
        '1\n',
      );
      expect(
        await File('${root.path}/services').readAsString(),
        contains('adblock restart'),
      );
      await File('${root.path}/services').writeAsString('');
      expect((await run(['configure', '1'])).exitCode, 0);
      expect(
        await File('${root.path}/services').readAsString(),
        isNot(contains('adblock restart')),
      );
      expect((await run(['configure', '0'])).exitCode, 0);
      expect(
        await File(
          '${root.path}/config/adblock.global.adb_report',
        ).readAsString(),
        '1\n',
      );
    },
  );

  test('new capture import preserves legacy database rows', () async {
    await sql('ALTER TABLE events DROP COLUMN outcome;');
    await sql(
      "INSERT INTO events(timestamp,client_ip,domain,qtype,matched_rule,event_key) VALUES(${now - 10},'192.168.1.20','legacy.test','A','legacy.test','old-key');",
    );
    await pcap('adb_report.pcap0', [
      (1, _packet(1, 'a.test')),
      (2, _packet(1, 'a.test', reply: true)),
    ]);
    await collected();
    expect(
      await sql('SELECT domain FROM events ORDER BY id;'),
      'legacy.test\na.test',
    );
    expect(
      await sql("SELECT outcome FROM events WHERE domain='legacy.test';"),
      'blocked',
    );
  });

  test(
    'SQLite write failure rolls back progress and retries the same capture',
    () async {
      await pcap('adb_report.pcap0', [
        (1, _packet(1, 'retry.test')),
        (2, _packet(1, 'retry.test', reply: true)),
      ]);
      await sql(
        "CREATE TRIGGER reject_import BEFORE INSERT ON events BEGIN SELECT RAISE(ABORT,'injected failure'); END;",
      );
      expect((await run(['collect'])).exitCode, isNot(0));
      expect(
        await sql(
          "SELECT count(*) FROM metadata WHERE key='capture_watermark';",
        ),
        '0',
      );
      await sql('DROP TRIGGER reject_import;');
      await collected();
      expect(await sql('SELECT domain FROM events;'), 'retry.test');
    },
  );

  test('concurrent importer lock prevents overlapping work', () async {
    await pcap('adb_report.pcap0', [
      (1, _packet(1, 'lock.test')),
      (2, _packet(1, 'lock.test', reply: true)),
    ]);
    final holder = await Process.start('/usr/bin/perl', [
      '-e',
      r'$|=1; open(my $f, ">", $ARGV[0]) or die; flock($f,2) or die; print "ready\n"; sleep 60;',
      '${root.path}/adblock-import.lock',
    ]);
    final errors = holder.stderr.drain<void>();
    final ready = holder.stdout.transform(const SystemEncoding().decoder).first;
    try {
      expect(
        await ready.timeout(const Duration(seconds: 5)),
        contains('ready'),
      );
      await collected();
      expect(await sql('SELECT count(*) FROM events;'), '0');
    } finally {
      holder.kill();
      await holder.exitCode;
      await errors;
    }
    await collected();
    expect(await sql('SELECT count(*) FROM events;'), '1');
  });

  test(
    'service termination stops its wait and leaves native captures intact',
    () async {
      await pcap('adb_report.pcap0', [
        (1, _packet(1, 'service.test')),
        (2, _packet(1, 'service.test', reply: true)),
      ]);
      final service = await Process.start('/bin/sh', [
        helper,
        'run',
      ], environment: env);
      final output = service.stdout.drain<void>();
      final errors = service.stderr
          .transform(const SystemEncoding().decoder)
          .join();
      try {
        for (
          var i = 0;
          i < 60 && await sql('SELECT count(*) FROM events;') == '0';
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        expect(await sql('SELECT count(*) FROM events;'), '1');
      } finally {
        service.kill();
      }
      expect(
        await service.exitCode.timeout(const Duration(seconds: 10)),
        0,
        reason: await errors,
      );
      await output;
      expect(
        root.listSync().where(
          (file) => file.path.contains('.adblock-reports.'),
        ),
        isEmpty,
      );
      expect(
        File('${root.path}/captures/adb_report.pcap0').existsSync(),
        isTrue,
      );
    },
  );

  test(
    'installer enables native reporting and deploys the shared importer',
    () {
      final installer = File(
        'openwrt-setup/standalone/install-adblock.sh',
      ).readAsStringSync();
      expect(installer, contains('openwalla-adblock-reports.awk'));
      expect(installer, contains('set_uci adblock.global.adb_report "1"'));
      expect(
        installer,
        isNot(contains('set_uci adblock.global.adb_report "0"')),
      );
      expect(installer, contains('interval_seconds 60'));
    },
  );
}
