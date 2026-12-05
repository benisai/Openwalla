import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Future<String> runAwk(String program, String input, List<String> vars) async {
  final process = await Process.start('awk', [...vars, program]);
  final output = process.stdout.transform(utf8.decoder).join();
  final errors = process.stderr.transform(utf8.decoder).join();
  process.stdin.write(input);
  await process.stdin.close();
  expect(await process.exitCode, 0, reason: await errors);
  return output;
}

void main() {
  final script = File(
    'openwrt-setup/files/openwalla-device-traffic-summary.sh',
  ).readAsStringSync();
  final conntrack = script
      .split('flows="\$flow_mode" \'\n')[1]
      .split("'\n\n# AP transmit")[0];
  final station = script
      .split('station dump 2>/dev/null | awk -v iface="\$iface" \'\n')[1]
      .split("'\n\tdone")[0];
  final json = script.split("} | awk '\n")[1].split("\n'\n")[0];
  const args = [
    '-v',
    'spec=3232235776:256',
    '-v',
    'localips=192.168.1.1',
    '-v',
    'flows=1',
  ];

  String flow(int timeout, int sport, {String local = '192.168.1.2'}) =>
      'ipv4 2 tcp 6 $timeout ESTABLISHED src=$local dst=8.8.8.8 '
      'sport=$sport dport=443 packets=1 bytes=100 '
      'src=8.8.8.8 dst=$local sport=443 dport=$sport packets=2 bytes=200\n';

  test('flow keys ignore timeouts and distinguish ports', () async {
    final first = (await runAwk(
      conntrack,
      flow(100, 1234),
      args,
    )).trim().split('\t');
    final next = (await runAwk(
      conntrack,
      flow(90, 1234),
      args,
    )).trim().split('\t');
    final other = (await runAwk(
      conntrack,
      flow(90, 1235),
      args,
    )).trim().split('\t');
    expect(first.take(3), ['192.168.1.2', '200', '100']);
    expect(first[3], next[3]);
    expect(first[3], isNot(other[3]));
  });

  test(
    'legacy aggregate mode and local router exclusions remain supported',
    () async {
      final output = await runAwk(
        conntrack,
        flow(100, 1234) +
            flow(100, 1235) +
            flow(100, 1236, local: '192.168.1.1'),
        [...args, '-v', 'flows=0'],
      );
      expect(output.trim(), '192.168.1.2\t400\t200');
    },
  );

  test('inbound DNAT counters use the local reply endpoint', () async {
    final output = await runAwk(
      conntrack,
      'ipv4 2 tcp 6 100 src=8.8.8.8 dst=10.20.30.40 sport=1234 dport=443 bytes=300 '
      'src=192.168.1.2 dst=8.8.8.8 sport=443 dport=1234 bytes=50\n',
      args,
    );
    expect(output.trim().split('\t').take(3), ['192.168.1.2', '300', '50']);
  });

  test(
    'station output reverses AP directions and ignores missing counters',
    () async {
      final output = await runAwk(
        station,
        'Station aa:bb:cc:dd:ee:ff (on wlan0)\n\trx bytes: 123\n\ttx bytes: 456\n'
        'Station 11:22:33:44:55:66 (on wlan0)\n\trx packets: 10\n',
        ['-v', 'iface=wlan0'],
      );
      expect(output.trim(), 'aa:bb:cc:dd:ee:ff\t456\t123\twlan0\tstation');
      final rows = jsonDecode(await runAwk(json, output, [])) as List;
      expect(rows.single['mac'], 'aa:bb:cc:dd:ee:ff');
      expect(rows.single['station'], true);
      expect(rows.single['rx_bytes'], 456);
      expect(rows.single['tx_bytes'], 123);
    },
  );
}
