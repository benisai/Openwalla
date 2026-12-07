import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openwalla/utils/visible_screen_polling.dart';

class _Probe extends StatefulWidget {
  const _Probe(this.events, this.poll);
  final List<bool> events;
  final VoidCallback poll;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> with VisibleScreenPolling<_Probe> {
  Timer? timer;

  @override
  void onPollingVisibilityChanged(bool visible) {
    widget.events.add(visible);
    timer?.cancel();
    if (visible) {
      widget.poll();
      timer = Timer.periodic(const Duration(seconds: 1), (_) => widget.poll());
    }
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('Poller'));
}

void main() {
  void pause(WidgetTester tester) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  }

  void resume(WidgetTester tester) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }

  testWidgets(
    'background, hidden route and dialog pause polls; return resumes once',
    (tester) async {
      final events = <bool>[];
      var polls = 0;
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          navigatorObservers: [livePollingRouteObserver],
          home: _Probe(events, () => polls++),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(polls, 3);
      pause(tester);
      final paused = polls;
      await tester.pump(const Duration(seconds: 20));
      expect(polls, paused);
      resume(tester);
      await tester.pump();
      expect(polls, paused + 1);
      await tester.pump(const Duration(seconds: 2));
      expect(polls, paused + 3);
      unawaited(
        navigator.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Other page')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final covered = polls;
      await tester.pump(const Duration(seconds: 20));
      expect(polls, covered);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(polls, covered + 1);
      unawaited(
        showDialog<void>(
          context: navigator.currentContext!,
          builder: (_) => const AlertDialog(content: Text('Settings')),
        ),
      );
      await tester.pumpAndSettle();
      final dialog = polls;
      await tester.pump(const Duration(seconds: 20));
      expect(polls, dialog);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(polls, dialog + 1);
      await tester.pumpWidget(const SizedBox.shrink());
      final disposed = polls;
      await tester.pump(const Duration(seconds: 20));
      expect(polls, disposed);
      expect(events.last, false);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('initial background mount does not start polling', (
    tester,
  ) async {
    pause(tester);
    final events = <bool>[];
    var polls = 0;
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [livePollingRouteObserver],
        home: _Probe(events, () => polls++),
      ),
    );
    await tester.pump(const Duration(seconds: 10));
    expect(polls, 0);
    resume(tester);
    await tester.pump();
    expect(polls, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
