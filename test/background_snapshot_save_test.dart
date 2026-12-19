import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart' hide Router;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openwalla/models/router.dart';
import 'package:openwalla/services/interfaces/api_service_interface.dart';
import 'package:openwalla/services/interfaces/auth_service_interface.dart';
import 'package:openwalla/services/router_service.dart';
import 'package:openwalla/services/router_snapshot_cache.dart';
import 'package:openwalla/services/router_access_guard.dart';
import 'package:openwalla/services/router_acl_service.dart';
import 'package:openwalla/state/app_state.dart';

class _SlowCache extends RouterSnapshotCache {
  Map<String, dynamic>? snapshot;
  final gate = Completer<void>();
  final started = <String>[];
  final saved = <String, Object?>{};
  final writes = <Future<void>>[];
  bool fail = false;

  @override
  Future<Map<String, dynamic>?> load(String id, String? fingerprint) async =>
      snapshot;

  @override
  Future<void> save(
    String id,
    String? fingerprint,
    String section,
    Object? value,
  ) {
    started.add('$id:$section');
    final write = gate.future.then((_) {
      if (fail) throw StateError('Disk unavailable');
      saved['$id:$section'] = RouterSnapshotCache.sanitize(value);
    });
    writes.add(write.catchError((Object _) {}));
    return write;
  }
}

class _Auth implements IAuthService {
  bool authenticated = true;
  @override
  bool get useHttps => false;
  @override
  String? get sysauth => authenticated ? 'token' : null;
  @override
  bool get isAuthenticated => authenticated;
  @override
  Future<void> login(
    String ipAddress,
    String username,
    String password,
    bool useHttps, {
    BuildContext? context,
    bool saveCredentials = true,
  }) async {
    authenticated = true;
  }

  @override
  Future<void> logout() async {
    authenticated = false;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Acl extends RouterAclService {
  @override
  Future<RouterAclStatus> check({
    required String host,
    required String username,
    required String password,
    int port = 22,
  }) async => RouterAclStatus.present;
}

class _Api implements IApiService {
  String serial = 'a';
  String? hostname;
  Completer<void>? dashboardStarted;
  final identityStarted = Completer<void>();
  Completer<void>? identityGate;
  final commands = <String>[];
  Object? infoFailure;
  bool probeFails = false;
  int probes = 0;
  int boardReads = 0;
  Completer<void>? boardGate;
  Map<String, dynamic> firewall = {'values': <String, dynamic>{}};
  bool firewallFails = false;
  bool portsFail = false;
  int systemReads = 0;
  int throughputReads = 0;
  Completer<dynamic>? infoGate;
  @override
  Future<dynamic> call(
    String ipAddress,
    String sysauth,
    bool useHttps, {
    required String object,
    required String method,
    Map<String, dynamic>? params,
    BuildContext? context,
    Duration? receiveTimeout,
    Duration? sendTimeout,
  }) async {
    if (method == 'getBuiltinEthernetPorts' || method == 'getBoardJSON') {
      if (portsFail) {
        throw StateError('Optional hardware inventory unavailable');
      }
      if (method == 'getBuiltinEthernetPorts') {
        return {
          'result': [
            {'device': 'lan1', 'role': 'lan'},
            {'device': 'wan', 'role': 'wan'},
          ],
        };
      }
      return {
        'network': {
          'lan': {
            'ports': ['lan1'],
          },
          'wan': {'device': 'wan'},
        },
      };
    }
    if (method == 'getNetworkDevices') {
      throughputReads++;
      return {
        'lan1': {
          'devtype': 'dsa',
          'link': {'carrier': true},
        },
        'wan': {
          'devtype': 'dsa',
          'link': {'carrier': false},
        },
      };
    }
    if (object == 'system' && method == 'board') {
      if (receiveTimeout == const Duration(seconds: 4)) {
        if (!identityStarted.isCompleted) identityStarted.complete();
        await identityGate?.future;
        return {'serial': serial};
      }
      if (receiveTimeout == const Duration(seconds: 3)) {
        probes++;
        if (probeFails) throw const SocketException('Network unreachable');
      } else {
        boardReads++;
        if (dashboardStarted?.isCompleted == false) {
          dashboardStarted!.complete();
        }
        if (boardGate != null) await boardGate!.future;
        if (hostname != null) return {'hostname': hostname};
      }
    }
    if (object == 'system' && method == 'info') {
      systemReads++;
      if (infoFailure != null) throw infoFailure!;
      if (infoGate != null) return infoGate!.future;
    }
    if (object == 'uci') {
      if (params?['config'] == 'firewall') {
        if (firewallFails) throw StateError('Firewall unavailable');
        return firewall;
      }
      return {
        'values': {
          'ping_monitor': {'target': '1.1.1.1', 'threshold': '200'},
        },
      };
    }
    if (object == 'network.interface') return {'interface': <dynamic>[]};
    if (object == 'file') {
      if (method == 'read') return {'data': '0'};
      final command = (params?['params'] as List?)?.last.toString() ?? '';
      commands.add(command);
      return {
        'code': 0,
        'stdout': command.contains('tail -n')
            ? '2026-10-27T12:00:00Z|1.1.1.1|OK|22|reply'
            : '',
      };
    }
    return <String, dynamic>{};
  }

  @override
  Future<Map<String, Set<String>>> fetchAllAssociatedWirelessMacsWithContext({
    required String ipAddress,
    required String sysauth,
    required bool useHttps,
    BuildContext? context,
  }) async => {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppState state;
  late _SlowCache cache;
  late RouterService routers;
  late _Api api;
  setUp(() async {
    RouterAccessGuard.offline = false;
    FlutterSecureStorage.setMockInitialValues({});
    routers = RouterService();
    await routers.addRouter(
      Router(
        id: 'router-a',
        ipAddress: '192.168.1.1',
        username: 'root',
        password: '',
        useHttps: false,
      ),
    );
    cache = _SlowCache();
    api = _Api();
    state = AppState.withServices(
      cache: cache,
      routerService: routers,
      apiService: api,
      authService: _Auth(),
      routerAclService: _Acl(),
    );
    await state.initialized;
  });
  test('verified login hands off saved data before one live refresh', () async {
    await routers.updateRouter(
      routers.selectedRouter!.copyWith(fingerprint: 'serial:a'),
    );
    cache.snapshot = {
      'sections': {
        'dashboard': {
          'data': {
            'boardInfo': {'hostname': 'Saved router'},
          },
        },
      },
    };
    final identity = api.identityGate = Completer<void>();
    final login = state.login(
      '192.168.1.1',
      'root',
      '',
      false,
      fromRouter: true,
      deferDashboardRefresh: true,
    );
    await api.identityStarted.future;
    expect(state.isLoading, isTrue);
    expect(state.dashboardData, isNull);
    expect(api.boardReads, 0);
    identity.complete();
    expect(await login, isTrue);
    expect(state.dashboardData?['boardInfo']['hostname'], 'Saved router');
    expect(state.showingSavedData, isTrue);
    expect(state.isDashboardLoading, isTrue);
    expect(api.boardReads, 0);

    final gate = api.boardGate = Completer<void>();
    final started = api.dashboardStarted = Completer<void>();
    api.hostname = 'Live router';
    final refresh = state.fetchDashboardData();
    expect(state.fetchDashboardData(), same(refresh));
    await started.future;
    expect(state.dashboardData?['boardInfo']['hostname'], 'Saved router');
    gate.complete();
    await refresh;
    expect(api.systemReads, 1);
    expect(state.dashboardData?['boardInfo']['hostname'], 'Live router');
    expect(state.isDashboardLoading, isFalse);
  });

  test('different router identity still rejects early login', () async {
    await routers.updateRouter(
      routers.selectedRouter!.copyWith(fingerprint: 'serial:a'),
    );
    api.serial = 'different';
    expect(
      await state.login(
        '192.168.1.1',
        'root',
        '',
        false,
        fromRouter: true,
        deferDashboardRefresh: true,
      ),
      isFalse,
    );
    expect(state.errorMessage, contains('different router'));
    expect(api.boardReads, 0);
  });
  test(
    'verified login without a snapshot shows the dashboard loading state',
    () async {
      await routers.updateRouter(
        routers.selectedRouter!.copyWith(fingerprint: 'serial:a'),
      );
      expect(
        await state.login(
          '192.168.1.1',
          'root',
          '',
          false,
          fromRouter: true,
          deferDashboardRefresh: true,
        ),
        isTrue,
      );
      expect(state.dashboardData, isNull);
      expect(state.showingSavedData, isFalse);
      expect(state.isDashboardLoading, isTrue);
      expect(api.boardReads, 0);
    },
  );
  tearDown(() async {
    if (!cache.gate.isCompleted) cache.gate.complete();
    await Future.wait(cache.writes);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    state.dispose();
    RouterAccessGuard.offline = false;
  });
  test('physical port inventory is included in dashboard cache', () async {
    await state.fetchDashboardData();
    expect(state.dashboardData?['ethernetPorts'], [
      {'name': 'lan1', 'label': 'LAN (lan1)', 'up': true},
      {'name': 'wan', 'label': 'WAN (wan)', 'up': false},
    ]);
    cache.gate.complete();
    await Future.wait(cache.writes);
    final snapshot = cache.saved['router-a:dashboard'] as Map;
    expect(snapshot['ethernetPorts'], state.dashboardData?['ethernetPorts']);
  });

  testWidgets('global dashboard timers stop while hidden and resume once', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await state.fetchDashboardData();
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    api.systemReads = api.throughputReads = 0;
    await tester.pump(const Duration(seconds: 15));
    expect(api.systemReads, 0);
    expect(api.throughputReads, 0);
    state.setDashboardPollingVisible(true);
    await tester.pump();
    expect(api.systemReads, 1);
    expect(api.throughputReads, 1);
    state.setDashboardPollingVisible(true);
    await tester.pump();
    expect(api.systemReads, 1);
    state.setDashboardPollingVisible(false);
    await tester.pump(const Duration(seconds: 30));
    expect(api.systemReads, 1);
    expect(api.throughputReads, 1);
    state.setDashboardPollingVisible(true);
    await tester.pump();
    expect(api.systemReads, 2);
    expect(api.throughputReads, 2);
    state.setDashboardPollingVisible(false);
  });

  testWidgets('slow polls never overlap and hidden responses are ignored', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await state.fetchDashboardData();
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    api.systemReads = 0;
    final gate = api.infoGate = Completer<dynamic>();
    state.setDashboardPollingVisible(true);
    await tester.pump(const Duration(seconds: 30));
    expect(api.systemReads, 1);
    state.setDashboardPollingVisible(false);
    gate.complete([
      0,
      {'uptime': 999999},
    ]);
    await tester.pump();
    expect((state.dashboardData?['sysInfo'] as Map?)?['uptime'], isNot(999999));
    api.infoGate = null;
    state.setDashboardPollingVisible(true);
    await tester.pump();
    expect(api.systemReads, 2);
    state.setDashboardPollingVisible(false);
  });
  test(
    'unsupported port inventory never prevents the dashboard from loading',
    () async {
      api.portsFail = true;
      await state.fetchDashboardData();
      expect(state.dashboardData, isNotNull);
      expect(state.dashboardError, isNull);
      expect((state.dashboardData?['ethernetPorts'] as List).length, 2);
    },
  );

  test(
    'non-network dashboard errors never enable global offline guard',
    () async {
      cache.gate.complete();
      await state.fetchDashboardData();
      api.infoFailure = const FormatException('Unexpected optional data');
      await state.fetchDashboardData();
      expect(state.showingSavedData, isTrue);
      expect(state.offlineViewing, isFalse);
      expect(state.routerConnectionLost, isFalse);
      expect(RouterAccessGuard.offline, isFalse);
      expect(api.probes, 0);
    },
  );

  test(
    'one network failure with a healthy probe stays live and can refresh',
    () async {
      cache.gate.complete();
      await state.fetchDashboardData();
      api.infoFailure = const SocketException('Temporary disconnect');
      await state.fetchDashboardData();
      expect(api.probes, 1);
      expect(state.routerConnectionLost, isFalse);
      expect(RouterAccessGuard.offline, isFalse);
      api.infoFailure = null;
      await state.fetchDashboardData();
      expect(state.showingSavedData, isFalse);
    },
  );

  test(
    'confirmed connection loss recovers automatically without entering explicit offline mode',
    () async {
      cache.gate.complete();
      await state.fetchDashboardData();
      api.infoFailure = const SocketException('Disconnected');
      api.probeFails = true;
      await state.fetchDashboardData();
      expect(state.offlineViewing, isFalse);
      expect(state.routerConnectionLost, isTrue);
      expect(RouterAccessGuard.offline, isTrue);
      api.infoFailure = null;
      api.probeFails = false;
      await Future<void>.delayed(const Duration(seconds: 11));
      expect(api.probes, greaterThanOrEqualTo(2));
      expect(state.routerConnectionLost, isFalse);
      expect(state.showingSavedData, isFalse);
      expect(RouterAccessGuard.offline, isFalse);
    },
  );

  test('overlapping dashboard refreshes share a single request', () async {
    cache.gate.complete();
    final gate = Completer<void>();
    api.boardGate = gate;
    final first = state.fetchDashboardData();
    final second = state.fetchDashboardData();
    expect(identical(first, second), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(api.boardReads, 1);
    gate.complete();
    await Future.wait([first, second]);
    expect(state.dashboardData, isNotNull);
  });

  test(
    'normal refresh can recover confirmed loss without a new login',
    () async {
      cache.gate.complete();
      await state.fetchDashboardData();
      api.infoFailure = const SocketException('Disconnected');
      api.probeFails = true;
      await state.fetchDashboardData();
      expect(RouterAccessGuard.offline, isTrue);
      api.infoFailure = null;
      api.probeFails = false;
      await state.fetchDashboardData();
      expect(RouterAccessGuard.offline, isFalse);
      expect(state.showingSavedData, isFalse);
    },
  );

  test(
    'a late failed refresh cannot switch the app offline after logout',
    () async {
      cache.gate.complete();
      await state.fetchDashboardData();
      final gate = Completer<void>();
      api.boardGate = gate;
      api.infoFailure = const SocketException('Disconnected');
      final pending = state.fetchDashboardData();
      await Future<void>.delayed(Duration.zero);
      await state.logout();
      gate.complete();
      await pending;
      expect(state.dashboardData, isNull);
      expect(state.offlineViewing, isFalse);
      expect(state.routerConnectionLost, isFalse);
      expect(RouterAccessGuard.offline, isFalse);
    },
  );

  test(
    'ping and settings return live values while disk saves are blocked',
    () async {
      final ping = await state.fetchPingMonitorSamples().timeout(
        const Duration(seconds: 2),
      );
      final settings = await state.fetchNetworkMonitorSettings().timeout(
        const Duration(seconds: 2),
      );
      expect(ping.single.latencyMs, 22);
      expect(settings.thresholdMs, 200);
      expect(cache.started, contains('router-a:performance-settings'));
      expect(cache.gate.isCompleted, isFalse);
      expect(cache.saved, isEmpty);
      cache.gate.complete();
      await Future.wait(cache.writes);
      expect(cache.saved.keys, contains('router-a:performance-settings'));
    },
  );

  test('warmup shares page reads without marking notifications seen', () async {
    cache.gate.complete();
    state.warmDeviceAndNotificationPages();
    await Future.wait([state.loadDevicesPage(), state.loadNotificationsPage()]);
    expect(state.devicesPageData(), isNotNull);
    expect(state.notificationsPageData, isNotNull);
    expect(
      api.commands.where(
        (command) => command.contains('FROM notifications WHERE'),
      ),
      hasLength(1),
    );
    expect(
      api.commands.any(
        (command) => command.contains('UPDATE notifications SET'),
      ),
      isFalse,
    );
    final count = api.commands.length;
    await state.loadNotificationsPage();
    await state.loadDevicesPage();
    expect(api.commands, hasLength(count));
    state.invalidateNotificationsPageData();
    expect(state.notificationsPageData, isNull);
    await state.loadNotificationsPage();
    expect(api.commands.length, greaterThan(count));
  });

  test('dashboard completion does not wait for snapshot persistence', () async {
    await state.fetchDashboardData().timeout(const Duration(seconds: 2));
    expect(state.dashboardData, isNotNull);
    expect(state.isDashboardLoading, isFalse);
    expect(cache.started, contains('router-a:dashboard'));
    expect(cache.saved, isEmpty);
    cache.gate.complete();
    await Future.wait(cache.writes);
    expect(cache.saved['router-a:dashboard'], isA<Map>());
  });

  test(
    'queued data stays attached to the router captured at fetch time',
    () async {
      await state.fetchDashboardData().timeout(const Duration(seconds: 2));
      await routers.addRouter(
        Router(
          id: 'router-b',
          ipAddress: '192.168.1.1',
          username: 'root',
          password: '',
          useHttps: false,
        ),
      );
      await routers.setSelectedRouter('router-b');
      cache.gate.complete();
      await Future.wait(cache.writes);
      expect(cache.saved, contains('router-a:dashboard'));
      expect(
        cache.saved.keys.any((key) => key.startsWith('router-b:')),
        isFalse,
      );
    },
  );

  test(
    'background save failure does not replace live data with an error',
    () async {
      cache.fail = true;
      await state.fetchDashboardData().timeout(const Duration(seconds: 2));
      cache.gate.complete();
      await Future.wait(cache.writes);
      expect(state.dashboardData, isNotNull);
      expect(state.showingSavedData, isFalse);
      expect(state.dashboardError, isNull);
    },
  );

  test(
    'dashboard quarantine comes from unique enabled firewall MACs and refreshes',
    () async {
      api.firewall = {
        'values': {
          'one': {
            '.type': 'rule',
            'name': 'openwalla_quarantine_one_lan',
            'src_mac': 'AA:BB:CC:DD:EE:FF',
          },
          'two': {
            '.type': 'rule',
            'name': 'openwalla_quarantine_one_wan',
            'src_mac': 'AA:BB:CC:DD:EE:FF',
          },
          'manual': {
            '.type': 'rule',
            'name': 'owrt_device_block_other',
            'src_mac': '11:22:33:44:55:66',
          },
          'disabled': {
            '.type': 'rule',
            'name': 'openwalla_quarantine_disabled',
            'src_mac': '22:33:44:55:66:77',
            'enabled': '0',
          },
        },
      };
      await state.fetchDashboardData();
      expect(state.dashboardData?['quarantinedMacs'], ['AA:BB:CC:DD:EE:FF']);
      expect(state.dashboardData?['quarantineRouterKey'], 'router-a:null');
      cache.gate.complete();
      await Future.wait(cache.writes);
      expect((cache.saved['router-a:dashboard'] as Map)['quarantinedMacs'], [
        'AA:BB:CC:DD:EE:FF',
      ]);
      api.firewall = {'values': <String, dynamic>{}};
      await state.refreshDashboardSummaryCounts();
      expect(state.dashboardData?['quarantinedMacs'], isEmpty);
    },
  );

  test(
    'failed firewall refresh preserves last known quarantine status',
    () async {
      api.firewall = {
        'values': {
          'one': {
            '.type': 'rule',
            'name': 'openwalla_quarantine_one',
            'src_mac': 'AA:BB:CC:DD:EE:FF',
          },
        },
      };
      await state.fetchDashboardData();
      api.firewallFails = true;
      await state.refreshDashboardSummaryCounts();
      expect(state.dashboardData?['quarantinedMacs'], ['AA:BB:CC:DD:EE:FF']);
      await state.fetchDashboardData();
      expect(state.dashboardData?['quarantinedMacs'], ['AA:BB:CC:DD:EE:FF']);
    },
  );
}
