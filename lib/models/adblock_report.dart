enum AdblockReportBackend { tcpdump, dnsmasq }

class AdblockDnsRequest {
  final int id;
  final DateTime timestamp;
  final String client;
  final String mac;
  final String deviceName;
  final String domain;
  final String type;
  final String matchedRule;
  final String outcome;
  bool get isBlocked => outcome == 'blocked';

  AdblockDnsRequest._(List<String> fields)
    : id = int.parse(fields[1]),
      timestamp = DateTime.fromMillisecondsSinceEpoch(
        int.parse(fields[2]) * 1000,
      ),
      client = fields[3],
      mac = fields[4],
      deviceName = fields[5],
      domain = fields[6],
      type = fields[7],
      matchedRule = fields[8],
      outcome = fields.length == 10 ? fields[9] : 'blocked';

  String get deviceLabel => deviceName.isEmpty ? client : deviceName;
}

class AdblockDnsHour {
  final DateTime time;
  final int allowed;
  final int blocked;

  AdblockDnsHour(List<String> fields)
    : time = DateTime.fromMillisecondsSinceEpoch(int.parse(fields[1]) * 1000),
      allowed = int.parse(fields[2]),
      blocked = int.parse(fields[3]);
}

class AdblockReport {
  final int total;
  final int matching;
  final DateTime? heartbeat;
  final List<AdblockDnsRequest> requests;
  final bool hasMore;
  final int allowed;
  final int blocked;
  final List<AdblockDnsHour> hours;
  final Duration collectionInterval;
  final AdblockReportBackend backend;
  final bool supportsBackendSelection;
  int? get nextId => requests.isEmpty ? null : requests.last.id;

  AdblockReport._(
    this.total,
    this.matching,
    this.heartbeat,
    this.requests,
    this.hasMore,
    this.allowed,
    this.blocked,
    this.hours,
    this.collectionInterval,
    this.backend,
    this.supportsBackendSelection,
  );

  factory AdblockReport.parse(String source, {int limit = 200}) {
    final lines = source.trim().split('\n');
    final summary = lines.first.split('|');
    if ((summary.length != 6 && summary.length != 8) || summary[0] != 'S') {
      throw const FormatException('Invalid SQLite report response');
    }
    final total = int.parse(summary[1]);
    final matching = int.parse(summary[2]);
    final heartbeat = int.parse(summary[5]);
    final rows = <AdblockDnsRequest>[];
    final hours = <AdblockDnsHour>[];
    var interval = 60;
    var backend = AdblockReportBackend.tcpdump;
    var supportsBackendSelection = false;
    for (final line in lines.skip(1)) {
      final fields = line.split('|');
      if (fields[0] == 'B' && fields.length == 2) {
        backend = AdblockReportBackend.values.firstWhere(
          (value) => value.name == fields[1],
          orElse: () => throw const FormatException('Invalid report backend'),
        );
        supportsBackendSelection = true;
        continue;
      }
      if (fields[0] == 'P' && fields.length == 2) {
        interval = int.parse(fields[1]);
        if (interval < 10 || interval > 3600) {
          throw const FormatException('Invalid collection interval');
        }
        continue;
      }
      if (fields[0] == 'H' && fields.length == 4) {
        hours.add(AdblockDnsHour(fields));
        continue;
      }
      if ((fields.length != 9 && fields.length != 10) ||
          fields[0] != 'R' ||
          (fields.length == 10 &&
              fields[9] != 'allowed' &&
              fields[9] != 'blocked')) {
        throw const FormatException('Invalid SQLite report row');
      }
      rows.add(AdblockDnsRequest._(fields));
    }
    return AdblockReport._(
      total,
      matching,
      heartbeat == 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(heartbeat * 1000),
      rows.take(limit).toList(),
      rows.length > limit,
      summary.length == 8 ? int.parse(summary[6]) : 0,
      summary.length == 8 ? int.parse(summary[7]) : total,
      hours,
      Duration(seconds: interval),
      backend,
      supportsBackendSelection,
    );
  }
}
