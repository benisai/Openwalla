import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openwalla/main.dart';
import 'package:openwalla/models/adblock_report.dart';
import 'package:openwalla/screens/adblock_reports_screen.dart';
import 'package:openwalla/screens/adblock_screen.dart';
import 'package:openwalla/screens/adblock_exclusions_screen.dart';
import 'package:openwalla/state/app_state.dart';

class _AdblockState extends ChangeNotifier implements AppState {
  OpenwrtAdblockSettings settings = const OpenwrtAdblockSettings(
    section: 'global',
    installed: true,
    enabled: true,
    safeSearch: false,
    reportEnabled: true,
    triggerInterface: 'wwan',
    dnsBackend: 'unbound',
    selectedFeeds: ['adguard', 'custom_feed'],
    serviceStatus: 'enabled',
  );
  final saves = <OpenwrtAdblockSettings>[];
  Completer<void>? gate;
  bool fail = false;
  bool failLoad = false;
  bool installed = true;
  int loads = 0;
  AdblockReport? activity;
  bool failActivity = false;

  @override
  Future<void> setAdblockReportsEnabled(OpenwrtAdblockSettings next) =>
      saveAdblockSettings(next);

  @override
  Future<AdblockReport?> fetchAdblockReport({
    String search = '',
    int? beforeId,
    int limit = 200,
  }) async {
    if (failActivity) throw StateError('Statistics unavailable');
    return activity;
  }

  @override
  Future<OpenwrtFeatureStatus> getOpenwrtFeatureStatus(
    OpenwrtFeature feature, {
    bool forceRefresh = false,
    BuildContext? context,
  }) async => OpenwrtFeatureStatus(
    feature: feature,
    label: 'AdBlock',
    installed: installed,
    checkedAt: DateTime.now(),
  );

  @override
  Future<OpenwrtAdblockSettings> fetchAdblockSettings({
    BuildContext? context,
  }) async {
    loads++;
    if (failLoad) throw StateError('Unavailable');
    return settings;
  }

  @override
  Future<void> saveAdblockSettings(OpenwrtAdblockSettings next) async {
    saves.add(next);
    if (gate != null) await gate!.future;
    if (fail) throw StateError('Router unavailable');
    settings = next;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<void> mount(
    WidgetTester tester,
    _AdblockState state, {
    ThemeMode mode = ThemeMode.dark,
  }) async {
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStateProvider.overrideWith((ref) => state)],
        child: MaterialApp(
          theme: ThemeData.light(),
          darkTheme: ThemeData.dark(),
          themeMode: mode,
          home: const AdblockScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder toggle(String key) => find.byKey(ValueKey(key));

  testWidgets('uses the original surface and compact theme-accent icons', (
    tester,
  ) async {
    await mount(tester, _AdblockState());
    final context = tester.element(toggle('adblock-enabled'));
    final colors = Theme.of(context).colorScheme;
    for (final iconData in [
      Icons.shield_outlined,
      Icons.playlist_add_check_rounded,
      Icons.search_rounded,
      Icons.devices_outlined,
    ]) {
      final icon = tester.widget<Icon>(find.byIcon(iconData));
      expect(icon.color, colors.primary);
      expect(icon.size, 22);
    }
    final surface = tester
        .widgetList<Material>(
          find.ancestor(
            of: toggle('adblock-enabled'),
            matching: find.byType(Material),
          ),
        )
        .firstWhere((material) => material.shape is RoundedRectangleBorder);
    expect(surface.color, colors.surface);
    await tester.tap(find.text('Feeds'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<CheckboxListTile>(toggle('feed-adguard')).selected,
      isTrue,
    );
  });

  testWidgets(
    'reports section is removed and disabled statistics can be enabled',
    (tester) async {
      final state = _AdblockState();
      state.settings = state.settings.copyWith(reportEnabled: false);
      await mount(tester, state);
      expect(find.text('Reports'), findsNothing);
      await tester.tap(find.byTooltip('Enable statistics'));
      await tester.pumpAndSettle();
      expect(state.saves.single.reportEnabled, isTrue);
      state.activity = AdblockReport.parse('S|0|0|0|0|0');
      await tester.tap(find.byTooltip('Retry statistics'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View reports'));
      await tester.pumpAndSettle();
      expect(find.byType(AdblockReportsScreen), findsOneWidget);
      expect(find.text('No DNS queries recorded yet.'), findsOneWidget);
    },
  );

  testWidgets(
    'controls stay ordered with collapsed feeds, status labels and no service panel',
    (tester) async {
      await mount(tester, _AdblockState());
      expect(find.text('Enabled'), findsOneWidget);
      expect(find.text('Disabled'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Block Ads')).dy,
        lessThan(tester.getTopLeft(find.text('Feeds')).dy),
      );
      expect(
        tester.getTopLeft(find.text('Feeds')).dy,
        lessThan(tester.getTopLeft(find.text('Safe Search')).dy),
      );
      expect(find.text('AdGuard'), findsNothing);
      for (final label in [
        'Service Controls',
        'Settings',
        'Apply Settings',
        'Apply Service State',
        'Startup trigger interface',
        'DNS-Based AdBlock',
      ]) {
        expect(find.text(label), findsNothing);
      }
      await tester.tap(find.text('Feeds'));
      await tester.pumpAndSettle();
      expect(find.text('AdGuard'), findsOneWidget);
      await tester.tap(find.text('Feeds'));
      await tester.pumpAndSettle();
      expect(find.text('AdGuard'), findsNothing);
    },
  );

  testWidgets('exclusions has its own page without a reports switch', (
    tester,
  ) async {
    final state = _AdblockState();
    await mount(tester, state);
    expect(find.byKey(const ValueKey('adblock-reports-enabled')), findsNothing);
    await tester.ensureVisible(find.text('Exclude Devices'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Exclude Devices'));
    await tester.pumpAndSettle();
    expect(find.byType(AdblockExclusionsScreen), findsOneWidget);
  });

  testWidgets(
    'activity shows retained totals and navigates to detailed reports',
    (tester) async {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final state = _AdblockState()
        ..activity = AdblockReport.parse(
          'S|100|100|$now|$now|$now|75|25\nH|${now ~/ 3600 * 3600}|75|25',
        );
      await mount(tester, state);
      expect(find.text('DNS Activity'), findsOneWidget);
      expect(find.textContaining('75 allowed'), findsOneWidget);
      expect(find.textContaining('25 blocked'), findsOneWidget);
      expect(find.text('25.0% blocked'), findsOneWidget);
      expect(find.text('Last 24 hours'), findsOneWidget);
      await tester.ensureVisible(find.text('View reports'));
      await tester.tap(find.text('View reports'));
      await tester.pumpAndSettle();
      expect(find.byType(AdblockReportsScreen), findsOneWidget);
    },
  );

  testWidgets('statistics failure does not prevent managing AdBlock', (
    tester,
  ) async {
    await mount(tester, _AdblockState()..failActivity = true);
    expect(find.text('DNS statistics unavailable'), findsOneWidget);
    expect(find.text('Unable to load AdBlock settings.'), findsNothing);
    await tester.tap(toggle('adblock-enabled'));
    await tester.pumpAndSettle();
    expect(find.text('DNS statistics unavailable'), findsNothing);
  });

  testWidgets(
    'Block Ads immediately saves service state and preserves hidden settings',
    (tester) async {
      final state = _AdblockState();
      await mount(tester, state);
      await tester.tap(toggle('adblock-enabled'));
      await tester.pumpAndSettle();
      expect(state.saves.single.enabled, isFalse);
      expect(state.saves.single.safeSearch, isFalse);
      expect(state.saves.single.triggerInterface, 'wwan');
      expect(state.saves.single.dnsBackend, 'unbound');
      expect(state.saves.single.reportEnabled, isTrue);
      expect(state.saves.single.selectedFeeds, ['adguard', 'custom_feed']);
      expect(state.loads, 1);
      expect(find.text('Feeds'), findsNothing);
      expect(find.text('Safe Search'), findsNothing);
      expect(find.text('Exclude Devices'), findsNothing);
      await tester.tap(toggle('adblock-enabled'));
      await tester.pumpAndSettle();
      expect(state.saves.last.enabled, isTrue);
      expect(find.text('Feeds'), findsOneWidget);
      expect(find.text('Safe Search'), findsOneWidget);
      expect(find.text('Exclude Devices'), findsOneWidget);
      expect(state.saves.last.selectedFeeds, ['adguard', 'custom_feed']);
      expect(state.saves.last.reportEnabled, isTrue);
    },
  );

  testWidgets(
    'initially disabled AdBlock hides dependent controls and keeps their settings',
    (tester) async {
      final state = _AdblockState();
      state.settings = state.settings.copyWith(
        enabled: false,
        safeSearch: true,
      );
      await mount(tester, state);
      expect(find.text('Block Ads'), findsOneWidget);
      expect(find.text('Feeds'), findsNothing);
      expect(find.text('Safe Search'), findsNothing);
      expect(find.text('Exclude Devices'), findsNothing);
      expect(state.saves, isEmpty);
      await tester.tap(toggle('adblock-enabled'));
      await tester.pumpAndSettle();
      expect(state.saves.single.safeSearch, isTrue);
      expect(state.saves.single.enabled, isTrue);
      expect(
        tester.widget<SwitchListTile>(toggle('adblock-safesearch')).value,
        isTrue,
      );
      expect(find.text('Exclude Devices'), findsOneWidget);
    },
  );

  testWidgets(
    'pending save locks both switches and feeds; failure restores values',
    (tester) async {
      final state = _AdblockState()
        ..gate = Completer<void>()
        ..fail = true;
      await mount(tester, state);
      await tester.tap(toggle('adblock-safesearch'));
      await tester.pump();
      expect(
        tester.widget<SwitchListTile>(toggle('adblock-enabled')).onChanged,
        isNull,
      );
      expect(
        tester.widget<SwitchListTile>(toggle('adblock-safesearch')).onChanged,
        isNull,
      );
      await tester.tap(find.text('Feeds'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.widget<CheckboxListTile>(toggle('feed-adguard')).onChanged,
        isNull,
      );
      state.gate!.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester.widget<SwitchListTile>(toggle('adblock-enabled')).value,
        isTrue,
      );
      expect(state.saves.length, 1);
      expect(find.text('Could not save AdBlock settings'), findsOneWidget);
      await tester.pumpAndSettle();
    },
  );

  testWidgets('failed disable restores dependent panels', (tester) async {
    final state = _AdblockState()..fail = true;
    await mount(tester, state);
    await tester.tap(toggle('adblock-enabled'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SwitchListTile>(toggle('adblock-enabled')).value,
      isTrue,
    );
    expect(find.text('Feeds'), findsOneWidget);
    expect(find.text('Safe Search'), findsOneWidget);
    expect(find.text('Exclude Devices'), findsOneWidget);
  });

  testWidgets('feed changes debounce and keep expansion open after saving', (
    tester,
  ) async {
    final state = _AdblockState();
    await mount(tester, state);
    await tester.tap(find.text('Feeds'));
    await tester.pumpAndSettle();
    await tester.tap(toggle('feed-adguard'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(toggle('feed-adguard_tracking'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(state.saves, isEmpty);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(state.saves.single.selectedFeeds, [
      'custom_feed',
      'adguard_tracking',
    ]);
    expect(find.text('AdGuard'), findsOneWidget);
    expect(state.loads, 1);
  });

  testWidgets('switch includes pending feed edits rather than dropping them', (
    tester,
  ) async {
    final state = _AdblockState();
    await mount(tester, state);
    await tester.tap(find.text('Feeds'));
    await tester.pumpAndSettle();
    await tester.tap(toggle('feed-adguard'));
    await tester.pump();
    await tester.tap(toggle('adblock-enabled'));
    await tester.pumpAndSettle();
    expect(state.saves.single.enabled, isFalse);
    expect(state.saves.single.selectedFeeds, ['custom_feed']);
    await tester.pump(const Duration(seconds: 1));
    expect(state.saves.length, 1);
  });

  testWidgets('failed feed save restores the last saved selection', (
    tester,
  ) async {
    final state = _AdblockState()..fail = true;
    await mount(tester, state);
    await tester.tap(find.text('Feeds'));
    await tester.pumpAndSettle();
    await tester.tap(toggle('feed-adguard'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(
      tester.widget<CheckboxListTile>(toggle('feed-adguard')).value,
      isTrue,
    );
    expect(find.textContaining('Save failed'), findsOneWidget);
  });

  testWidgets('loading errors have a retry', (tester) async {
    final state = _AdblockState()..failLoad = true;
    await mount(tester, state);
    expect(find.text('Unable to load AdBlock settings.'), findsOneWidget);
    state.failLoad = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Block Ads'), findsOneWidget);
  });

  for (final mode in ThemeMode.values.where(
    (mode) => mode != ThemeMode.system,
  )) {
    testWidgets('compact and expanded layout fits narrow screen in $mode', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final state = _AdblockState()
        ..activity = AdblockReport.parse(
          'S|100|100|$now|$now|$now|75|25\nH|${now ~/ 3600 * 3600}|75|25',
        );
      await mount(tester, state, mode: mode);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Feeds'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Feeds'));
      await tester.pumpAndSettle();
      expect(find.text('AdGuard'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
