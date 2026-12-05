import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openwalla/main.dart';
import 'package:openwalla/models/client.dart';
import 'package:openwalla/screens/adblock_exclusions_screen.dart';
import 'package:openwalla/services/adblock_exclusions_service.dart';
import 'package:openwalla/state/app_state.dart';

class _State extends ChangeNotifier implements AppState {
  bool supported = true;
  bool failLoad = false;
  bool failDevices = false;
  bool failSave = false;
  Completer<void>? gate;
  Set<String>? saved;

  @override
  Future<AdblockExclusions> fetchAdblockExclusions() async {
    if (failLoad) throw StateError('Disconnected');
    return AdblockExclusions(
      section: 'global',
      supported: supported,
      enabled: true,
      macs: const ['aa:bb:cc:dd:ee:ff'],
      ipv4: '1.1.1.1',
      ipv6: '2606:4700:4700::1111',
    );
  }

  @override
  Future<List<Client>> loadDevicesPage({
    bool aggregate = false,
    bool force = false,
  }) async {
    if (failDevices) throw StateError('No device data');
    return [
      Client(
        ipAddress: '192.168.1.20',
        macAddress: '11:22:33:44:55:66',
        hostname: 'Pixel',
      ),
    ];
  }

  @override
  Future<void> saveAdblockExclusions({
    required Set<String> macs,
    required String ipv4,
    required String ipv6,
  }) async {
    saved = macs;
    if (gate != null) await gate!.future;
    if (failSave) throw StateError('Rejected');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final saveButton = find.widgetWithIcon(IconButton, Icons.check_rounded);
  Future<void> mount(WidgetTester tester, _State state) async {
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStateProvider.overrideWith((ref) => state)],
        child: const MaterialApp(home: AdblockExclusionsScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'search preserves existing unknown MAC and saves selected devices',
    (tester) async {
      final state = _State();
      await mount(tester, state);
      expect(find.text('1 excluded'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Search devices'),
        'Pixel',
      );
      await tester.pumpAndSettle();
      final pixel = find.byKey(const ValueKey('exclude-11:22:33:44:55:66'));
      await tester.ensureVisible(pixel);
      await tester.pumpAndSettle();
      await tester.tap(pixel);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Save exclusions'));
      await tester.pumpAndSettle();
      expect(state.saved, {'aa:bb:cc:dd:ee:ff', '11:22:33:44:55:66'});
    },
  );

  testWidgets('validates resolver addresses before any write', (tester) async {
    final state = _State();
    await mount(tester, state);
    await tester.enterText(
      find.byKey(const ValueKey('exclusions-ipv4')),
      'not-an-ip',
    );
    await tester.tap(find.byTooltip('Save exclusions'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid IPv4 address'), findsOneWidget);
    expect(state.saved, isNull);
  });

  testWidgets('device-list failure preserves configured exclusions', (
    tester,
  ) async {
    final state = _State()..failDevices = true;
    await mount(tester, state);
    expect(
      find.textContaining('Existing exclusions are preserved'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Save exclusions'));
    await tester.pumpAndSettle();
    expect(state.saved, {'aa:bb:cc:dd:ee:ff'});
  });

  testWidgets('unsupported version disables save', (tester) async {
    await mount(tester, _State()..supported = false);
    expect(find.textContaining('does not support nftables'), findsOneWidget);
    expect(tester.widget<IconButton>(saveButton).onPressed, isNull);
  });

  testWidgets('failed save retains selection and permits retry', (
    tester,
  ) async {
    final state = _State()
      ..failSave = true
      ..gate = Completer<void>();
    await mount(tester, state);
    await tester.tap(find.byTooltip('Save exclusions'));
    await tester.pump();
    expect(tester.widget<IconButton>(saveButton).onPressed, isNull);
    state.gate!.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Could not save exclusions'), findsOneWidget);
    expect(find.text('1 excluded'), findsOneWidget);
    expect(tester.widget<IconButton>(saveButton).onPressed, isNotNull);
    await tester.pumpAndSettle();
  });

  testWidgets('load errors can be retried', (tester) async {
    final state = _State()..failLoad = true;
    await mount(tester, state);
    expect(find.textContaining('Could not load exclusions'), findsOneWidget);
    state.failLoad = false;
    await tester.tap(find.byTooltip('Retry exclusions'));
    await tester.pumpAndSettle();
    expect(find.text('1 excluded'), findsOneWidget);
  });

  testWidgets('narrow layout supports enlarged text', (tester) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await mount(tester, _State());
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(ListView), const Offset(0, -350));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
