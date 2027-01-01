import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:new_bot_mobile/devices/alert_target.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

final class LiveDecisions {
  LiveDecisions(this.link, this.bot, this.open, this.changed);

  final ComputerLink? link;
  final String bot;
  final VoidCallback open, changed;

  static const _channel = MethodChannel('newbot/island');
  static LiveDecisions? _visible;
  static bool get _supported => defaultTargetPlatform == TargetPlatform.iOS;

  static Future<T?> _invoke<T>(
    String method, [
    Map<String, Object>? data,
  ]) async {
    try {
      return await _channel.invokeMethod<T>(method, data);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static void listen(PhoneStore store, ValueChanged<AlertTarget> navigate) {
    if (!_supported) return;
    Future<void> take({bool initial = false}) async {
      final token = await _invoke<String>('take');
      if (initial && _visible == null) await _invoke<void>('end');
      if (token == null) return;
      final current = _visible;
      final target = current != null && current._token == token
          ? current._target
          : AlertTarget.take(store, token);
      if (target != null && target.kind == 'island') navigate(target);
    }

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'available') await take();
      final current = _visible;
      if (call.method == 'ended' &&
          current != null &&
          current._token == call.arguments) {
        current._setLive(false);
      }
    });
    unawaited(take(initial: true));
  }

  static void stopListening() {
    if (_supported) _channel.setMethodCallHandler(null);
  }

  static bool showing(ComputerLink? link, String bot) =>
      _visible?.link == link && _visible?.bot == bot;

  static bool reopen(ComputerLink? link, String bot) {
    if (!showing(link, bot)) return false;
    _visible?.open();
    return true;
  }

  bool live = false;
  String? _token;
  AlertTarget? _target;
  (int, int, String)? _last;
  Timer? _refresh;

  void _setLive(bool value) {
    if (live == value) return;
    live = value;
    changed();
  }

  void update(
    int count,
    Strings strings, {
    required bool visible,
    required bool allowed,
    required PhoneStore? phone,
  }) {
    if (!visible) {
      close();
      return;
    }
    _visible = this;
    if (!_supported) return;
    final computer = link;
    final store = computer == null ? phone : computer.store;
    final grant = computer?.session?.grant;
    final pin = computer?.computer?.id;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    if (computer?.session == null && computer?.problem == null && pin != null) {
      return;
    }
    if (!allowed ||
        count == 0 ||
        store == null ||
        computer != null &&
            (pin == null || grant == null || !computer.can('read'))) {
      _end();
      return;
    }
    if (_target == null || _target?.grant != grant || _target?.pin != pin) {
      _end();
      final target = AlertTarget('island', bot, '', pin: pin, grant: grant);
      try {
        _token = target.save(store);
        _target = target;
      } on Exception {
        return;
      }
    }
    final next = (computer?.generation ?? 0, count, strings.localeName);
    if (_last == next) return;
    _last = next;
    _refresh?.cancel();
    final token = _token;
    if (token == null) return;
    unawaited(_sync(token, next, strings));
  }

  Future<void> _sync(
    String token,
    (int, int, String) stamp,
    Strings strings,
  ) async {
    final enabled = await _invoke<bool>('sync', {
      'token': token,
      'count': stamp.$2,
      'summary': strings.decisionCount(stamp.$2),
      'refresh': strings.refreshDecisions,
      'view': strings.viewDecisions,
    });
    if (_token != token || _last != stamp) return;
    _setLive(enabled == true);
    if (live) {
      _refresh = Timer(const Duration(minutes: 4), () {
        _last = null;
        changed();
      });
    }
  }

  void _end() {
    _refresh?.cancel();
    final token = _token;
    if (token != null) unawaited(_invoke<bool>('end', {'token': token}));
    _token = null;
    _target = null;
    _last = null;
    _setLive(false);
  }

  void close() {
    if (_visible == this) _visible = null;
    live = false;
    _end();
  }
}
