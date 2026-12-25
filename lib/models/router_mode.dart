enum RouterOperatingMode {
  router('router', 'Router'),
  accessPoint('ap', 'Access Point');

  const RouterOperatingMode(this.value, this.label);
  final String value;
  final String label;
  static RouterOperatingMode parse(String value) => values.firstWhere(
    (mode) => mode.value == value,
    orElse: () => throw const FormatException('Invalid router mode'),
  );
}

class RouterModeStatus {
  RouterModeStatus.parse(String source) {
    final fields = source.trim().split('|');
    if (fields.length != 14 || fields[0] != 'S') {
      throw const FormatException('Invalid Router Mode status');
    }
    mode = RouterOperatingMode.parse(fields[1]);
    apSupported = fields[2] == '1';
    reason = fields[3];
    currentIp = fields[4];
    routerIp = fields[5];
    transactionId = fields[6];
    target = fields[7].isEmpty ? null : RouterOperatingMode.parse(fields[7]);
    targetIp = fields[8];
    remaining = int.parse(fields[9]);
    ready = fields[10] == '1';
    lastId = fields[11];
    lastResult = fields[12];
    previousIp = fields[13];
  }
  late final RouterOperatingMode mode;
  late final bool apSupported;
  late final String reason;
  late final String currentIp;
  late final String routerIp;
  late final String transactionId;
  late final RouterOperatingMode? target;
  late final String targetIp;
  late final int remaining;
  late final bool ready;
  late final String lastId;
  late final String lastResult;
  late final String previousIp;
  bool get canRestoreRouter =>
      mode == RouterOperatingMode.accessPoint && routerIp.isNotEmpty;
}

class RouterModeTransaction {
  const RouterModeTransaction({
    required this.id,
    required this.target,
    required this.targetIp,
    required this.previousIp,
  });
  final String id;
  final RouterOperatingMode target;
  final String targetIp;
  final String previousIp;
}
