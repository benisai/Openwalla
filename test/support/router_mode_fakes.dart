import 'dart:io';
import 'package:flutter/material.dart';
import 'package:openwalla/models/router.dart' as model;
import 'package:openwalla/models/router_mode.dart';
import 'package:openwalla/services/interfaces/api_service_interface.dart';
import 'package:openwalla/services/router_mode_service.dart';

class ModeApi implements IApiService {
  bool supported = true;
  bool missing = false;
  bool ready = true;
  bool losePrepareReply = false;
  String serial = 'mode-test';
  String currentIp = '192.168.1.1';
  String routerIp = '';
  String mode = 'router';
  String? pending;
  String target = '';
  String targetIp = '';
  String previousIp = '';
  String lastId = '';
  String lastResult = '';
  final commands = <List<String>>[];
  final logins = <String>[];

  String get status => [
    'S',
    mode,
    supported ? '1' : '0',
    supported ? '' : 'Unsupported VLAN layout',
    currentIp,
    routerIp,
    pending ?? '',
    target,
    targetIp,
    '180',
    ready ? '1' : '0',
    lastId,
    lastResult,
    previousIp,
  ].join('|');

  @override
  Future<String> login(
    String address,
    String username,
    String password,
    bool https, {
    BuildContext? context,
  }) async {
    logins.add(address);
    return 'candidate-token';
  }

  @override
  Future<dynamic> call(
    String address,
    String auth,
    bool https, {
    required String object,
    required String method,
    Map<String, dynamic>? params,
    BuildContext? context,
    Duration? receiveTimeout,
    Duration? sendTimeout,
  }) async {
    if (object == 'system') {
      return [
        0,
        {'serial': serial},
      ];
    }
    if (object == 'network.interface.lan') {
      return [
        0,
        {'device': 'br-lan'},
      ];
    }
    if (object == 'network.device') {
      return [
        0,
        {'macaddr': '02:11:22:33:44:55'},
      ];
    }
    if (object == 'file') {
      final args = (params!['params'] as List).cast<String>();
      commands.add(args);
      if (missing) {
        return [
          0,
          {
            'code': 127,
            'stderr':
                'Update Basic Router Setup to install Router Mode recovery.',
          },
        ];
      }
      switch (args.first) {
        case 'status':
          return [
            0,
            {'code': 0, 'stdout': status},
          ];
        case 'prepare':
          pending = args[1];
          target = args[2];
          previousIp = currentIp;
          targetIp = target == 'ap' ? args[3] : routerIp;
          if (losePrepareReply) {
            throw const SocketException('Response dropped during apply');
          }
          return [
            0,
            {'code': 0, 'stdout': 'T|$pending|$targetIp|$previousIp|180'},
          ];
        case 'confirm':
          lastId = pending!;
          lastResult = 'confirmed';
          pending = null;
          mode = target;
          currentIp = targetIp;
          target = '';
          targetIp = '';
          if (mode == 'ap') routerIp = previousIp;
          previousIp = '';
          return [
            0,
            {'code': 0},
          ];
        case 'revert':
          lastId = pending!;
          lastResult = 'rolled_back';
          pending = null;
          currentIp = previousIp;
          target = '';
          targetIp = '';
          previousIp = '';
          return [
            0,
            {'code': 0},
          ];
      }
    }
    throw StateError('Unexpected RPC $object.$method');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

RouterModeService modeService(ModeApi api) => RouterModeService(
  api: api,
  router: model.Router(
    id: 'router-a',
    ipAddress: '192.168.1.1:8080',
    username: 'root',
    password: '',
    useHttps: false,
    fingerprint: 'serial:mode-test',
  ),
  token: 'original-token',
);

Future<RouterModeTransaction> prepareMode(RouterModeService service) async =>
    service.prepare(
      await service.load(),
      RouterOperatingMode.accessPoint,
      ip: '192.168.8.2',
      mask: '255.255.255.0',
      gateway: '192.168.8.1',
    );
