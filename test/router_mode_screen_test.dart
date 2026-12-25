import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openwalla/main.dart';
import 'package:openwalla/models/router_mode.dart';
import 'package:openwalla/screens/manage_device_screen.dart';
import 'package:openwalla/screens/router_mode_screen.dart';
import 'package:openwalla/services/router_mode_service.dart';
import 'package:openwalla/state/app_state.dart';
import 'support/router_mode_fakes.dart';

class _State extends ChangeNotifier implements AppState {
  _State(this.api);
  final ModeApi api;
  int finished = 0;
  @override
  RouterModeService createRouterModeService() => modeService(api);
  @override
  Future<void> finishRouterModeChange(
    RouterModeService service,
    String address,
    RouterOperatingMode mode,
  ) async {
    finished++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<void> mount(
    WidgetTester tester,
    _State state, {
    bool manage = false,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStateProvider.overrideWith((ref) => state)],
        child: MaterialApp(
          home: manage ? const ManageDeviceScreen() : const RouterModeScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.labelText == label,
  );
  Future<void> enter(WidgetTester tester, String label, String value) async {
    await tester.ensureVisible(field(label));
    await tester.enterText(field(label), value);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        finder,
        180,
        scrollable: find.byType(Scrollable).last,
      );
    }
    await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Manage Router opens the mode page and missing recovery is read-only',
    (tester) async {
      final api = ModeApi()..missing = true;
      await mount(tester, _State(api), manage: true);
      await tap(tester, find.text('Router Mode'));
      expect(find.byType(RouterModeScreen), findsOneWidget);
      expect(find.textContaining('Update Basic Router Setup'), findsOneWidget);
      expect(find.text('Switch to Access Point'), findsNothing);
    },
  );
  testWidgets(
    'invalid addresses never prepare; confirmed AP offers Switch Back to Router',
    (tester) async {
      final state = _State(ModeApi());
      await mount(tester, state);
      await enter(tester, 'AP Management IP', '999.999.999.999');
      await enter(tester, 'Upstream Gateway', '192.168.8.1');
      await tap(tester, find.byType(CheckboxListTile));
      await tap(
        tester,
        find.widgetWithText(FilledButton, 'Switch to Access Point'),
      );
      expect(
        state.api.commands.where((args) => args.first == 'prepare'),
        isEmpty,
      );
      await tester.drag(find.byType(ListView), const Offset(0, 1600));
      await tester.pumpAndSettle();
      expect(find.textContaining('Enter a valid AP address'), findsOneWidget);
      await enter(tester, 'AP Management IP', '192.168.8.2');
      await tap(
        tester,
        find.widgetWithText(FilledButton, 'Switch to Access Point'),
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(find.text('Keep Settings'), findsOneWidget);
      expect(state.finished, 0);
      await tap(tester, find.widgetWithText(FilledButton, 'Keep Settings'));
      expect(state.finished, 1);
      expect(find.text('Current: Access Point'), findsOneWidget);
      expect(find.text('Switch Back to Router'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  for (final width in [320.0, 800.0]) {
    testWidgets(
      'Router mode form fits $width with larger text and restores a saved Router profile',
      (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 1.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final api = ModeApi()
          ..mode = 'ap'
          ..currentIp = '192.168.8.2'
          ..routerIp = '192.168.1.1'
          ..supported = false;
        await mount(tester, _State(api));
        expect(find.textContaining('Restore the saved Router'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Switch Back to Router'),
          180,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('Switch Back to Router'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
