import 'package:flutter_test/flutter_test.dart';
import 'package:openwalla/services/adblock_exclusions_service.dart';

void main() {
  late AdblockExclusionsService service;
  late Map<String, dynamic> values;
  late List<Map<String, dynamic>> writes;
  late List<String> commands;
  bool supported = true;
  bool rejectSet = false;
  bool restartFails = false;
  bool commitFails = false;
  setUp(() {
    supported = true;
    rejectSet = false;
    restartFails = false;
    commitFails = false;
    values = {
      '.type': 'adblock',
      'adb_enabled': '1',
      'adb_nftallow': '1',
      'adb_nftmacallow': ['AA:BB:CC:DD:EE:FF'],
    };
    writes = [];
    commands = [];
    service = AdblockExclusionsService(
      call: (object, method, params) async {
        if (object == 'uci' && method == 'get') {
          return [
            0,
            {
              'values': {'global': values},
            },
          ];
        }
        if (object == 'file') {
          final command = (params['params'] as List).last as String;
          commands.add(command);
          if (command.contains('grep -q')) {
            return [
              0,
              {'code': 0, 'stdout': supported ? 'supported' : ''},
            ];
          }
          return [
            0,
            {'code': restartFails ? 1 : 0},
          ];
        }
        writes.add({'method': method, ...params});
        return [
          (method == 'set' && rejectSet) || (method == 'commit' && commitFails)
              ? 6
              : 0,
        ];
      },
    );
  });

  test(
    'loads persistent policy and uses Cloudflare only when DNS is unset',
    () async {
      var result = await service.load();
      expect(result.supported, isTrue);
      expect(result.macs, ['aa:bb:cc:dd:ee:ff']);
      expect(result.ipv4, '1.1.1.1');
      expect(result.ipv6, '2606:4700:4700::1111');
      values['adb_allowdnsv4'] = '9.9.9.9';
      values['adb_allowdnsv6'] = '';
      result = await service.load();
      expect(result.ipv4, '9.9.9.9');
      expect(result.ipv6, '');
      expect(writes, isEmpty);
    },
  );

  test(
    'sets native MAC allow list, commits and restarts without touching other policies',
    () async {
      await service.save(
        macs: {'AA:BB:CC:DD:EE:FF'},
        ipv4: '1.1.1.1',
        ipv6: '2606:4700:4700::1111',
      );
      expect(writes.map((write) => write['method']), ['set', 'commit']);
      expect(writes.first['values'], {
        'adb_nftallow': '1',
        'adb_nftmacallow': ['aa:bb:cc:dd:ee:ff'],
        'adb_allowdnsv4': '1.1.1.1',
        'adb_allowdnsv6': '2606:4700:4700::1111',
      });
      expect(commands.last, '/etc/init.d/adblock restart');
      expect(writes.toString(), isNot(contains('adb_nftremote')));
      expect(writes.toString(), isNot(contains('adb_report')));
      expect(writes.toString(), isNot(contains('adb_feed')));
    },
  );

  test(
    'removing last device deletes MAC list but preserves active interface bypass',
    () async {
      values['adb_nftdevallow'] = ['br-guest'];
      await service.save(macs: {}, ipv4: '1.1.1.1', ipv6: '');
      expect(writes.first['method'], 'delete');
      expect(writes.first['option'], 'adb_nftmacallow');
      expect((writes[1]['values'] as Map)['adb_nftallow'], '1');
      writes.clear();
      await expectLater(
        service.save(macs: {}, ipv4: '', ipv6: ''),
        throwsArgumentError,
      );
      expect(writes, isEmpty);
      writes.clear();
      values.remove('adb_nftdevallow');
      await service.save(macs: {}, ipv4: '1.1.1.1', ipv6: '');
      expect((writes[1]['values'] as Map)['adb_nftallow'], '0');
    },
  );

  test(
    'rejects invalid DNS, injection, unsupported routers and disabled AdBlock before writes',
    () async {
      for (final entry in [
        ({'invalid'}, '1.1.1.1', ''),
        ({'aa:bb:cc:dd:ee:ff'}, '1.1.1.1;reboot', ''),
        ({'aa:bb:cc:dd:ee:ff'}, '::1', ''),
        ({'aa:bb:cc:dd:ee:ff'}, '', ''),
        ({'aa:bb:cc:dd:ee:ff'}, '', 'fe80::1%eth0'),
      ]) {
        await expectLater(
          service.save(macs: entry.$1, ipv4: entry.$2, ipv6: entry.$3),
          throwsArgumentError,
        );
      }
      supported = false;
      expect((await service.load()).supported, isFalse);
      await expectLater(
        service.save(macs: {}, ipv4: '', ipv6: ''),
        throwsStateError,
      );
      supported = true;
      values['adb_enabled'] = '0';
      await expectLater(
        service.save(macs: {}, ipv4: '', ipv6: ''),
        throwsStateError,
      );
      expect(writes, isEmpty);
    },
  );

  test(
    'does not restart after rejected settings or commit; restart errors propagate',
    () async {
      rejectSet = true;
      await expectLater(
        service.save(macs: {'aa:bb:cc:dd:ee:ff'}, ipv4: '1.1.1.1', ipv6: ''),
        throwsStateError,
      );
      expect(writes.length, 1);
      expect(commands, isNot(contains('/etc/init.d/adblock restart')));
      rejectSet = false;
      commitFails = true;
      await expectLater(
        service.save(macs: {'aa:bb:cc:dd:ee:ff'}, ipv4: '1.1.1.1', ipv6: ''),
        throwsStateError,
      );
      expect(commands, isNot(contains('/etc/init.d/adblock restart')));
      commitFails = false;
      restartFails = true;
      await expectLater(
        service.save(macs: {'aa:bb:cc:dd:ee:ff'}, ipv4: '1.1.1.1', ipv6: ''),
        throwsStateError,
      );
    },
  );

  test('does not accidentally activate dormant interface exclusions', () async {
    values['adb_nftallow'] = '0';
    values['adb_nftdevallow'] = ['br-guest'];
    await expectLater(
      service.save(macs: {'aa:bb:cc:dd:ee:ff'}, ipv4: '1.1.1.1', ipv6: ''),
      throwsStateError,
    );
    expect(writes, isEmpty);
  });
}
