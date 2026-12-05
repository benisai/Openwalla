// SPDX-License-Identifier: GPL-3.0-or-later
// Delta strategy adapted from YALA's bandwidth monitor.
// Copyright (C) 2026 @nightcodex7; Copyright (C) 2025-2026 cogwheel0.

class LiveDeviceTrafficCounter {
  final String ip;
  final String mac;
  final int downloadBytes;
  final int uploadBytes;
  final String flowKey;
  final bool station;

  const LiveDeviceTrafficCounter({
    required this.ip,
    required this.mac,
    required this.downloadBytes,
    required this.uploadBytes,
    this.flowKey = '',
    this.station = false,
  });

  String get deviceKey => mac.isEmpty ? ip : mac.toLowerCase();
  String get sampleKey => '$deviceKey|${station ? "station" : "flow"}|$flowKey';
}

class LiveTrafficRate {
  final LiveDeviceTrafficCounter counter;
  final double download;
  final double upload;
  const LiveTrafficRate(this.counter, this.download, this.upload);
}

class LiveTrafficTracker {
  Map<String, LiveDeviceTrafficCounter> _previous = {};
  DateTime? _time;

  void reset() {
    _previous = {};
    _time = null;
  }

  List<LiveTrafficRate> sample(
    List<LiveDeviceTrafficCounter> counters,
    DateTime time,
  ) {
    final elapsed = _time == null
        ? 0.0
        : time.difference(_time!).inMicroseconds / 1000000;
    final valid = elapsed >= 0.4 && elapsed <= 60;
    final stations = counters
        .where((c) => c.station)
        .map((c) => c.deviceKey)
        .toSet();
    final previousFlows = _previous.values
        .where((c) => !c.station)
        .map((c) => c.deviceKey)
        .toSet();
    final next = <String, LiveDeviceTrafficCounter>{};
    final totals = <String, LiveTrafficRate>{};
    for (final counter in counters) {
      if (!counter.station && stations.contains(counter.deviceKey)) continue;
      if (next.containsKey(counter.sampleKey)) continue;
      next[counter.sampleKey] = counter;
      final previous = _previous[counter.sampleKey];
      // A new flow contributes its bytes, but a new station needs a baseline.
      final freshFlow =
          !counter.station &&
          counter.flowKey.isNotEmpty &&
          previousFlows.contains(counter.deviceKey);
      double down = 0, up = 0;
      if (valid && (previous != null || freshFlow)) {
        down =
            _delta(
              counter.downloadBytes,
              previous?.downloadBytes ?? 0,
              flow: counter.flowKey.isNotEmpty && !counter.station,
            ) /
            elapsed;
        up =
            _delta(
              counter.uploadBytes,
              previous?.uploadBytes ?? 0,
              flow: counter.flowKey.isNotEmpty && !counter.station,
            ) /
            elapsed;
      }
      final total = totals[counter.deviceKey];
      totals[counter.deviceKey] = LiveTrafficRate(
        counter,
        (total?.download ?? 0) + down,
        (total?.upload ?? 0) + up,
      );
    }
    _previous = next;
    _time = time;
    return totals.values
        .map(
          (rate) => LiveTrafficRate(
            rate.counter,
            rate.download > 1250000000 ? 0 : rate.download,
            rate.upload > 1250000000 ? 0 : rate.upload,
          ),
        )
        .toList();
  }

  int _delta(int current, int previous, {required bool flow}) {
    if (current >= previous) return current - previous;
    if (previous > 0xE0000000 &&
        previous <= 0xFFFFFFFF &&
        current < 0x20000000) {
      return 0x100000000 - previous + current;
    }
    return flow ? current : 0;
  }
}
