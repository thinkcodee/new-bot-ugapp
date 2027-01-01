import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';
import 'package:new_bot_mobile/pairing/session.dart';

typedef ScanLabels = ({String prompt, String cancel});

abstract interface class PhoneTransport {
  Future<Pairing?> read();
  Future<void> save(Pairing pairing);
  Future<void> remove();
  Future<String?> scan(ScanLabels labels);
  Stream<String> pair(Invitation invitation, String code, {Pairing? local});
  Stream<Frame> watch(Pairing pairing, {void Function()? onBatch});
  Future<void> forget(Pairing pairing);
  Future<Frame> act(Pairing pairing, Map<String, Object> action);
}

class NativeTransport implements PhoneTransport {
  NativeTransport([String slot = ''])
    : _channel = MethodChannel('newbot/pairing$slot'),
      _connection = EventChannel('newbot/connection$slot'),
      _tailscale = EventChannel('newbot/tailscale$slot'),
      _actions = EventChannel('newbot/action$slot');
  final MethodChannel _channel;
  final EventChannel _connection;
  final EventChannel _tailscale;
  final EventChannel _actions;
  @override
  Future<Frame> act(Pairing pairing, Map<String, Object> action) async {
    final frames = _frames(
      'action',
      pairing.host,
      pairing.pin,
      token: pairing.token,
      fields: action,
    );
    // Canceling on the first frame can leave the native end event buffered for the next action.
    Frame? receipt;
    await for (final frame in frames) {
      receipt = receipt == null ? frame : Failure(Problem.invalid);
    }
    if (receipt is Failure) throw receipt.error;
    return receipt ?? (throw Problem.offline);
  }

  @override
  Future<Pairing?> read() async {
    final data = await _channel.invokeMethod<String>('read');
    return data == null ? null : Pairing.decode(data);
  }

  @override
  Future<void> save(Pairing pairing) =>
      _channel.invokeMethod<void>('save', pairing.encode());
  @override
  Future<void> remove() => _channel.invokeMethod<void>('remove');
  @override
  Future<String?> scan(ScanLabels labels) async {
    try {
      return await _channel.invokeMethod<String>('scan', {
        'prompt': labels.prompt,
        'cancel': labels.cancel,
      });
    } on PlatformException catch (error) {
      throw switch (error.code) {
        'permission' => Problem.permission,
        'cameraBusy' => Problem.cameraBusy,
        _ => Problem.camera,
      };
    }
  }

  @override
  Stream<String> pair(Invitation invitation, String code, {Pairing? local}) {
    if (invitation.isTailscale != (local != null) ||
        (local != null && local.pin != invitation.pin)) {
      return Stream.error(Problem.identity);
    }
    return _frames(
      'pair',
      local?.host ?? invitation.host,
      invitation.pin,
      token: local?.token,
      fields: {
        if (local != null) 'tailscaleHost': invitation.host,
        'phone': defaultTargetPlatform == TargetPlatform.android
            ? 'Android'
            : 'iPhone',
        'code': code,
        'invite': invitation.nonce,
      },
    ).map((frame) {
      if (frame is Grant) return frame.token;
      throw Problem.invalid;
    });
  }

  @override
  Stream<Frame> watch(Pairing pairing, {void Function()? onBatch}) => _frames(
    'bots',
    pairing.host,
    pairing.pin,
    token: pairing.token,
  ).expand(_Batches(onBatch).accept);
  @override
  Future<void> forget(Pairing pairing) async {
    final frame = await _frames(
      'forget',
      pairing.host,
      pairing.pin,
      token: pairing.token,
    ).firstWhere((_) => true, orElse: () => throw Problem.offline);
    if (frame is! Removed) throw Problem.invalid;
  }

  Stream<Frame> _frames(
    String operation,
    String host,
    String pin, {
    String? token,
    Map<String, Object> fields = const {},
  }) {
    final arguments = {
      'operation': operation,
      'host': host,
      'pin': base64.encode(base64Url.decode(base64Url.normalize(pin))),
      'body': jsonEncode(
        operation == 'action' ? fields : {...request, ...fields},
      ),
      'token': ?token,
    };
    // A late native end event must not close a new subscription on the other route.
    final channel = switch (operation) {
      'action' => _actions,
      'bots' || 'forget' when host.startsWith('100.') => _tailscale,
      _ => _connection,
    };
    return channel
        .receiveBroadcastStream(arguments)
        .map((data) {
          if (data is! Uint8List) throw Problem.invalid;
          try {
            final frame = parseFrame(jsonDecode(utf8.decode(data)));
            if (frame is Failure && operation != 'action') throw frame.error;
            return frame;
          } on FormatException {
            throw Problem.invalid;
          }
        })
        .handleError((Object error) {
          if (error is! PlatformException) throw error;
          throw switch (error.code) {
            'identity' => Problem.identity,
            'invalid' => Problem.invalid,
            _ => Problem.offline,
          };
        });
  }
}

class _Batches {
  _Batches(this.onBatch);
  final void Function()? onBatch;
  SessionBatch? _first;
  final _bots = <String, String>{};
  final _profiles = <String, Bot>{};
  final _threads = <String, SharedThread>{};

  List<Frame> accept(Frame frame) {
    if (frame is! SessionBatch) {
      if (_first != null) throw Problem.invalid;
      return [frame];
    }
    final first = _first ??= frame;
    final initial = first.snapshot.session;
    final part = frame.snapshot;
    final session = part.session;
    if (initial == null ||
        session == null ||
        frame.offset != _bots.length ||
        frame.total != first.total ||
        frame.protocol != first.protocol ||
        part.sequence != first.snapshot.sequence ||
        initial.grant != session.grant ||
        initial.recipient != session.recipient ||
        !setEquals(initial.permissions, session.permissions) ||
        part.bots.keys.any(_bots.containsKey)) {
      throw Problem.invalid;
    }
    if (frame.offset == 0) onBatch?.call();
    _bots.addAll(part.bots);
    _profiles.addAll(part.profiles);
    _threads.addAll(session.threads);
    if (_bots.length < frame.total) return [];
    final groups = first.snapshot.groups;
    if (groups.any((group) => group.ids.any((id) => !_bots.containsKey(id)))) {
      throw Problem.invalid;
    }
    final snapshot = Snapshot(
      part.sequence,
      Map.unmodifiable(_bots),
      (
        grant: session.grant,
        recipient: session.recipient,
        permissions: session.permissions,
        threads: Map.unmodifiable(_threads),
      ),
      Map.unmodifiable(_profiles),
      groups,
    );
    _first = null;
    _bots.clear();
    _profiles.clear();
    _threads.clear();
    return [snapshot];
  }
}
