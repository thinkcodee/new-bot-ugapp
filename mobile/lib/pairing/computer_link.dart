import 'dart:async';
import 'dart:math';
import 'dart:convert';

import 'package:new_bot_mobile/storage/phone_store.dart';
import 'package:new_bot_mobile/pairing/session.dart';

import 'package:flutter/foundation.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/pairing/phone_transport.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';

part 'computer_messages.dart';
part 'computer_pairing.dart';

final class OutgoingMessage {
  OutgoingMessage(this.text, this._after);
  final String text;
  final int _after;
  bool _accepted = false;
  bool get accepted => _accepted;
}

final class ComputerLink extends ChangeNotifier {
  ComputerLink(this._transport, {this.store, this.contains});
  final PhoneStore? store;
  final bool Function(String pin)? contains;
  Session? _session;
  Session? get session => _session;
  final _identities = <bool, String>{};
  String? get _identity => _identities[_viaTailscale];
  bool _viaTailscale = false;
  bool get hasTailscale => _pairing?.tailscale != null;
  bool get viaTailscale => _viaTailscale && _online != null;

  bool onOtherRoute(String grant) {
    if (!hasTailscale || _session == null || _session?.grant == grant) {
      return false;
    }
    final other = _identities[!_viaTailscale];
    // After a cold start the LAN grant remains unknown until the first local snapshot.
    return other == null ? viaTailscale : other == '${_pairing?.pin}/$grant';
  }

  bool get needsTailscaleCheck => hasTailscale && _problem == Problem.identity;
  bool get verifyingTailscale => needsTailscaleCheck && _stream != null;
  bool get failedOnTailscale => _viaTailscale && _problem == Problem.identity;
  bool _tailscaleRevoked = false;
  bool get tailscaleRevoked => _tailscaleRevoked;
  Pairing? get _active => _viaTailscale ? _pairing?.tailscale : _pairing;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  bool _acting = false;
  bool get acting => _acting;
  int get generation => _generation;

  void rename(String name) {
    final target = _computer;
    if (target == null || name.trim().isEmpty) return;
    store?.rename(target.id, name.trim());
    target.name = name.trim();
    notifyListeners();
  }

  String? _sendingDraft;
  final _liveQueue = <String>{};
  final _outgoing = <String, List<OutgoingMessage>>{};
  bool can(String permission) =>
      session?.permissions.contains(permission) == true;
  Future<PanelPage> inspect(
    String bot,
    String section, {
    String? id,
    int? before,
    String? query,
  }) async {
    final result = await act({
      'kind': 'inspect',
      'section': section,
      'botId': bot,
      'id': ?id,
      'before': ?before,
      'query': ?query,
    });
    if (result is! PanelPage) throw Problem.invalid;
    return result;
  }

  Future<Frame> act(Map<String, Object> action) async {
    final paired = _active;
    final current = _session;
    final generation = _generation;
    if (_acting) throw Problem.busy;
    if (paired == null || _online == null || current == null) {
      throw Problem.offline;
    }
    if (!current.allows(action)) throw Problem.denied;
    _acting = true;
    notifyListeners();
    try {
      final frame = await _transport.act(paired, action);
      if (generation != _generation) throw Problem.offline;
      return frame;
    } on Problem catch (error) {
      if (generation == _generation &&
          (error == Problem.revoked || error == Problem.identity)) {
        _failed(error);
      }
      rethrow;
    } finally {
      _acting = false;
      if (!_disposed) {
        notifyListeners();
        if (_liveQueue.isNotEmpty) unawaited(_drain());
      }
    }
  }

  final PhoneTransport _transport;
  Device? _computer;
  Device? get computer => _computer;
  Connection? _online;
  Pairing? _pairing;
  StreamSubscription<Frame>? _stream;
  StreamIterator<String>? _pending;
  bool get canCancel => _pending != null;
  Future<void> cancelPair() async => _pending?.cancel();
  Timer? _retry;
  Timer? _localTimeout;
  Timer? _offlineNotice;
  Timer? _stable;
  final _random = Random();
  int _attempt = 0;
  int _generation = 0;
  bool _disposed = false;
  bool _paused = false;
  List<BotGroup> _groups = const [];
  List<BotGroup> get groups => _groups;
  Map<String, Bot> _profiles = const {};
  Bot bot(String id) => _profiles[id] ?? Bot(id, _names[id] ?? "");
  Map<String, String> _names = const {};
  Map<String, String> get names => _names;
  Problem? _problem;
  Problem? get problem => _problem;
  String? _code;
  String? get code => _code;
  bool _busy = false;
  bool get busy => _busy;
  bool get canReconnect =>
      _pairing != null &&
      _problem != Problem.identity &&
      _problem != Problem.upgrade;
  Future<String?> scan(ScanLabels labels) => _transport.scan(labels);

  void _stop() {
    _offlineNotice?.cancel();
    _offlineNotice = null;
    _dropStream();
  }

  void _dropStream() {
    _localTimeout?.cancel();
    _stable?.cancel();
    _liveQueue.clear();
    _outgoing.clear();
    _sendingDraft = null;
    _generation++;
    _retry?.cancel();
    unawaited(_stream?.cancel());
    _stream = null;
    _online?.disconnect();
    _online = null;
    _names = const {};
    _profiles = const {};
    _groups = const [];
    _session = null;
    _computer?.clearShared();
  }

  void reconnect({bool tailscale = false}) {
    if (_paused ||
        _disposed ||
        !canReconnect ||
        _busy ||
        (tailscale && !hasTailscale)) {
      return;
    }
    _stop();
    _attempt = 0;
    _problem = null;
    _watch(tailscale: tailscale);
  }

  void reverifyTailscale() {
    if (!needsTailscaleCheck || verifyingTailscale || _acting) return;
    _watch(tailscale: true, reverify: true);
  }

  void cancelVerification() {
    if (!verifyingTailscale) return;
    _stop();
    notifyListeners();
  }

  void _waitForComputer() {
    _offlineNotice ??= Timer(const Duration(seconds: 6), () {
      _problem = Problem.offline;
      notifyListeners();
    });
  }

  void _watch({bool tailscale = false, bool reverify = false}) {
    if (_paused || _disposed || _busy || (!canReconnect && !reverify)) return;
    if (_viaTailscale != tailscale) {
      _computer?.discardExcept(const []);
      _viaTailscale = tailscale;
    }
    final pairing = _active;
    if (pairing == null) return;
    final generation = _generation;
    if (reverify) {
      _offlineNotice = Timer(const Duration(seconds: 20), cancelVerification);
    }
    if (_problem == null) _waitForComputer();
    if (!tailscale && hasTailscale) {
      _localTimeout = Timer(const Duration(seconds: 4), () {
        if (generation == _generation && _online == null) {
          _failed(Problem.offline);
        }
      });
    }
    var next = 0;
    _stream = _transport
        .watch(
          pairing,
          onBatch: () {
            if (generation == _generation) _localTimeout?.cancel();
          },
        )
        .listen(
          (frame) {
            if (generation != _generation) return;
            if (frame is Snapshot) {
              if (frame.sequence < next) return;
              if (frame.sequence != next) {
                _failed(Problem.invalid);
                return;
              }
              next++;
              if (tailscale && frame.session == null) {
                _failed(Problem.invalid);
                return;
              }
              if (frame.session case final session?) {
                final identity = '${pairing.pin}/${session.grant}';
                if ((_identity != null && identity != _identity) ||
                    _identities[!tailscale] == identity) {
                  _failed(Problem.identity);
                  return;
                }
                if (tailscale && _identity == null) {
                  store?.setOption('tailscale/${pairing.pin}', session.grant);
                }
                _identities[tailscale] = identity;
              }
              _online ??= _computer?.connect(tailscale: tailscale);
              _names = frame.bots;
              _profiles = frame.profiles;
              _groups = frame.groups;
              if (can('execute') !=
                  (frame.session?.permissions.contains('execute') == true)) {
                _liveQueue.clear();
              }
              _session = frame.session;
              _outgoing.removeWhere(
                (id, _) =>
                    !can('send') || _session?.threads.containsKey(id) != true,
              );
              _computer?.discardExcept(frame.session?.threads.keys ?? const []);
              if (frame.session case final session?) {
                final identity = _identities[tailscale]!;
                int active = 0;
                int pending = 0;
                for (final item in session.threads.entries) {
                  final current = _computer?.thread(Bot(item.key, ''));
                  if (current == null) continue;
                  final messages = item.value;
                  final position = 'read/$identity/${item.key}';
                  final through = int.tryParse(store?.option(position) ?? '');
                  _reconcile(item.key, current, messages.messages);
                  current.sync(
                    _sendingDraft == item.key
                        ? current.draft
                        : store?.remoteDraft(identity, item.key) ??
                              current.draft,
                    messages.messages,
                    readThrough: through,
                  );
                  final latest = messages.messages.lastOrNull?.sequence;
                  if (latest != null &&
                      (current.isOpen || through == null) &&
                      latest != through) {
                    store?.setOption(position, '$latest');
                  }
                  active += messages.tasks
                      .where(
                        (task) =>
                            task.status == 'running' ||
                            task.status == 'waiting',
                      )
                      .length;
                  pending += messages.questions.length;
                }
                _computer?.refresh(active, pending);
              } else {
                _computer?.refresh(0, 0);
              }
              if (next == 1) {
                _localTimeout?.cancel();
                _offlineNotice?.cancel();
                _offlineNotice = null;
                _problem = null;
                if (_attempt > 0) {
                  _stable = Timer(
                    const Duration(seconds: 20),
                    () => _attempt = 0,
                  );
                }
              }
              notifyListeners();
              unawaited(_drain());
              return;
            }
            _failed(frame is Failure ? frame.error : Problem.invalid);
          },
          onError: (Object error) {
            if (generation == _generation) {
              _failed(error is Problem ? error : Problem.offline);
            }
          },
          onDone: () {
            if (generation == _generation) _failed(Problem.offline);
          },
        );
    notifyListeners();
  }

  void _failed(Problem issue) {
    if (verifyingTailscale && issue != Problem.upgrade) {
      _stop();
      if (issue == Problem.revoked) unawaited(_removeTailscale());
      notifyListeners();
      return;
    }
    if (issue == Problem.offline) {
      final fallback = hasTailscale && !_viaTailscale && _online == null;
      _dropStream();
      if (_problem != Problem.offline) {
        _problem = null;
        _waitForComputer();
      }
      if (fallback) {
        _watch(tailscale: true);
        return;
      }
    } else {
      _stop();
      _problem = issue;
    }
    if (issue == Problem.revoked) {
      if (_viaTailscale) {
        unawaited(_removeTailscale());
      } else {
        _pairing = null;
        unawaited(_erase());
      }
    } else if ((issue == Problem.offline || issue == Problem.invalid) &&
        !_paused) {
      final ceiling = 600 << min(_attempt++, 4);
      final delay = ceiling - _random.nextInt(ceiling ~/ 4);
      _retry = Timer(Duration(milliseconds: delay), _watch);
    }
    notifyListeners();
  }

  void pause() {
    _paused = true;
    _stop();
    notifyListeners();
  }

  void resume() {
    if (!_paused && !needsUnlock) return;
    _paused = false;
    if (_busy) return;
    if (needsUnlock) {
      unawaited(restore());
      return;
    }
    reconnect();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(cancelPair());
    _stop();
    _computer?.dispose();
    super.dispose();
  }
}

String operationId() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}
