import 'package:flutter_test/flutter_test.dart';
import 'package:openwalla/services/throughput_service.dart';

void main() {
  test(
    'baseline reset preserves bounded history and ignores bytes from time away',
    () async {
      final service = ThroughputService();
      Map<String, dynamic> sample(int bytes) => {
        'eth0': {
          'stats': {'rx_bytes': bytes, 'tx_bytes': bytes},
        },
      };
      service.updateThroughput(sample(100), {'eth0'});
      await Future<void>.delayed(const Duration(milliseconds: 150));
      service.updateThroughput(sample(200), {'eth0'});
      expect(service.currentRxRate, greaterThan(0));
      final history = service.rxHistory;
      service.resetBaseline();
      expect(service.rxHistory, history);
      expect(service.currentRxRate, 0);
      service.updateThroughput(sample(100000000), {'eth0'});
      expect(service.currentRxRate, 0);
      expect(service.getCurrentRxRateForInterface('eth0'), 0);
      for (var i = 0; i < 60; i++) {
        service.resetBaseline();
        service.updateThroughput(sample(100000000 + i), {'eth0'});
      }
      expect(service.rxHistory.length, lessThanOrEqualTo(50));
      expect(
        service.getRxHistoryForInterface('eth0').length,
        lessThanOrEqualTo(50),
      );
    },
  );
}
