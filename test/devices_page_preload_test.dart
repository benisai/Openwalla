import 'dart:async';

import 'package:flutter/material.dart' hide Router;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openwalla/main.dart';
import 'package:openwalla/models/client.dart';
import 'package:openwalla/models/router.dart';
import 'package:openwalla/screens/clients_screen.dart';
import 'package:openwalla/state/app_state.dart';
import 'package:openwalla/widgets/luci_loading_states.dart';

class _DeviceState extends ChangeNotifier implements AppState {
  final List<Client> preloaded;
  final pending = Completer<List<Client>>();
  _DeviceState(this.preloaded);
  @override
  bool get clientsAggregateAllRouters => false;
  @override
  Router get selectedRouter => Router(
    id: 'router-a',
    ipAddress: '192.168.1.1',
    username: 'root',
    password: '',
    useHttps: false,
  );
  @override
  String? get dashboardError => null;
  @override
  List<Client>? devicesPageData({bool aggregate = false}) => preloaded;
  @override
  Future<List<Client>> loadDevicesPage({
    bool aggregate = false,
    bool force = false,
  }) => pending.future;
  @override
  bool isInternetPaused(String mac) => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final width in [320.0, 390.0, 800.0, 1280.0]) {
    for (final scale in [1.0, 1.5]) {
      testWidgets(
        'device status tiles fill width with capped height at $width and text scale $scale',
        (tester) async {
          tester.view.physicalSize = Size(width, 1000);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final state = _DeviceState([
            Client(
              ipAddress: '192.168.1.2',
              macAddress: 'AA:BB:CC:DD:EE:FF',
              hostname: 'Phone',
            ),
          ]);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [appStateProvider.overrideWith((ref) => state)],
              child: const MaterialApp(home: ClientsScreen()),
            ),
          );
          await tester.pump();
          for (final label in ['Online', 'Blocked', 'Offline']) {
            final tile = find.byKey(ValueKey('device-status-$label'));
            final size = tester.getSize(tile);
            final expectedWidth = (width - 32 - 24) / 3;
            expect(size.width, closeTo(expectedWidth, 0.01));
            expect(size.height, closeTo(expectedWidth.clamp(0, 152), 0.01));
          }
          expect(
            tester
                .getTopLeft(find.byKey(const ValueKey('device-status-Online')))
                .dx,
            closeTo(16, 0.01),
          );
          expect(
            tester
                .getTopRight(
                  find.byKey(const ValueKey('device-status-Offline')),
                )
                .dx,
            closeTo(width - 16, 0.01),
          );
          await tester.tap(find.byKey(const ValueKey('device-status-Offline')));
          await tester.pump();
          expect(find.text('No Offline Clients'), findsOneWidget);
          expect(tester.takeException(), isNull);
          state.pending.complete(state.preloaded);
          await tester.pumpAndSettle();
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }

  for (final empty in [false, true]) {
    testWidgets('preloaded devices (empty=$empty) render while refresh waits', (
      tester,
    ) async {
      final state = _DeviceState(
        empty
            ? []
            : [
                Client(
                  ipAddress: '192.168.1.2',
                  macAddress: 'AA:BB:CC:DD:EE:FF',
                  hostname: 'Preloaded Phone',
                ),
              ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appStateProvider.overrideWith((ref) => state)],
          child: const MaterialApp(home: ClientsScreen()),
        ),
      );
      await tester.pump();
      expect(find.byType(LuciSkeleton), findsNothing);
      if (!empty) expect(find.text('Preloaded Phone'), findsOneWidget);
      expect(tester.takeException(), isNull);
      state.pending.complete(state.preloaded);
      await tester.pumpAndSettle();
    });
  }
}
