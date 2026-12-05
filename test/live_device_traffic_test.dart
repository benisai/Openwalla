import 'package:flutter_test/flutter_test.dart';
import 'package:openwalla/models/live_device_traffic.dart';

LiveDeviceTrafficCounter counter(
  String flow,
  int down, {
  int up = 0,
  bool station = false,
  String mac = 'aa:bb',
}) => LiveDeviceTrafficCounter(
  ip: '192.168.1.2',
  mac: mac,
  downloadBytes: down,
  uploadBytes: up,
  flowKey: flow,
  station: station,
);

void main() {
  final start = DateTime(2026);
  late LiveTrafficTracker tracker;
  setUp(() => tracker = LiveTrafficTracker());

  test('closed connections cannot mask active connection traffic', () {
    tracker.sample([counter('closed', 100000), counter('active', 100)], start);
    final rates = tracker.sample([
      counter('active', 300, up: 80),
    ], start.add(const Duration(seconds: 2)));
    expect(rates.single.download, 100);
    expect(rates.single.upload, 40);
  });

  test('new flows contribute without counting their first global baseline', () {
    expect(tracker.sample([counter('a', 100)], start).single.download, 0);
    final rates = tracker.sample([
      counter('b', 600),
    ], start.add(const Duration(seconds: 3)));
    expect(rates.single.download, 200);
  });

  test('station bytes take priority without double counting conntrack', () {
    tracker.sample([
      counter('flow', 100),
      counter('wlan0', 1000, station: true),
    ], start);
    final rates = tracker.sample([
      counter('flow', 9000),
      counter('wlan0', 1600, up: 60, station: true),
    ], start.add(const Duration(seconds: 3)));
    expect(rates, hasLength(1));
    expect(rates.single.download, 200);
    expect(rates.single.upload, 20);
  });

  test('station resets and source changes establish safe baselines', () {
    tracker.sample([counter('wlan0', 5000, station: true)], start);
    expect(
      tracker
          .sample([
            counter('wlan0', 10, station: true),
          ], start.add(const Duration(seconds: 2)))
          .single
          .download,
      0,
    );
    expect(
      tracker
          .sample([
            counter('flow', 9000),
          ], start.add(const Duration(seconds: 4)))
          .single
          .download,
      0,
    );
  });

  test('32-bit wrap and reused flow tuple counters are handled', () {
    tracker.sample([counter('a', 0xFFFFFFF0)], start);
    expect(
      tracker
          .sample([counter('a', 16)], start.add(const Duration(seconds: 2)))
          .single
          .download,
      16,
    );
    tracker.reset();
    tracker.sample([counter('a', 1000)], start);
    expect(
      tracker
          .sample([counter('a', 20)], start.add(const Duration(seconds: 2)))
          .single
          .download,
      10,
    );
  });

  test('long gaps, reset and implausible rates do not produce spikes', () {
    tracker.sample([counter('a', 100)], start);
    expect(
      tracker
          .sample([
            counter('a', 100000),
          ], start.add(const Duration(seconds: 61)))
          .single
          .download,
      0,
    );
    tracker.reset();
    expect(tracker.sample([counter('a', 100000)], start).single.download, 0);
    expect(
      tracker
          .sample([
            counter('a', 10000000000),
          ], start.add(const Duration(seconds: 2)))
          .single
          .download,
      0,
    );
  });

  test('legacy aggregate responses and duplicate flow rows are safe', () {
    tracker.sample([counter('', 100)], start);
    expect(
      tracker
          .sample([
            counter('', 300),
            counter('', 300),
          ], start.add(const Duration(seconds: 2)))
          .single
          .download,
      100,
    );
  });

  test(
    'many simultaneous connections are summed only after individual deltas',
    () {
      tracker.sample(List.generate(2000, (i) => counter('$i', 1000)), start);
      final rates = tracker.sample(
        List.generate(1000, (i) => counter('$i', 1010)),
        start.add(const Duration(seconds: 2)),
      );
      expect(rates.single.download, 5000);
    },
  );
}
