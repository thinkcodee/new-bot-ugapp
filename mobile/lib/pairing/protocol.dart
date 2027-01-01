import 'package:new_bot_mobile/pairing/session.dart';
import 'package:new_bot_mobile/devices/device.dart';

import 'dart:convert';

const request = {
  'versions': [7, 6, 5, 4, 3, 2, 1],
  'capability': 'botNames',
};
const _invalid = FormatException('Invalid mobile protocol');
const _maxBots = 256;
final _identifier = RegExp(r'^[a-zA-Z0-9_-]{1,40}$');

bool _opaque(String text, int size) {
  if (text.length != size || !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(text)) {
    return false;
  }
  return base64Url
          .encode(base64Url.decode(base64Url.normalize(text)))
          .replaceAll('=', '') ==
      text;
}

bool _address(String host, {bool tailscale = false}) {
  final numbers = host.split('.').map(int.tryParse).nonNulls.toList();
  if (numbers.length != 4 ||
      numbers.join('.') != host ||
      numbers.any((value) => value < 0 || value > 255)) {
    return false;
  }
  if (tailscale) {
    return numbers.first == 100 &&
        numbers[1] >= 64 &&
        numbers[1] <= 127 &&
        !(numbers[1] == 100 && (numbers[2] == 0 || numbers[2] == 100)) &&
        !(numbers[1] == 115 && (numbers[2] == 92 || numbers[2] == 93));
  }
  return host == '127.0.0.1' ||
      numbers.first == 10 ||
      numbers.first == 192 && numbers[1] == 168 ||
      numbers.first == 172 && numbers[1] >= 16 && numbers[1] <= 31;
}

class Invitation {
  const Invitation._(this.host, this.pin, this.nonce, this.isTailscale);
  final String host;
  final String pin;
  final String nonce;
  final bool isTailscale;

  factory Invitation.parse(String text) {
    if (text.length > 128) throw _invalid;
    if (text.trim().split(RegExp(r'\s+')) case [
      final marker,
      final host,
      final pin,
      final nonce,
    ]) {
      final tailscale = marker == 'NBT1';
      if ((marker == 'NB1' || tailscale) &&
          _address(host, tailscale: tailscale) &&
          _opaque(pin, 43) &&
          _opaque(nonce, 22)) {
        return Invitation._(host, pin, nonce, tailscale);
      }
    }
    throw _invalid;
  }
}

class Pairing {
  const Pairing(this.host, this.pin, this.token) : tailscale = null;
  const Pairing._(this.host, this.pin, this.token, this.tailscale);
  final String host;
  final String pin;
  final String token;
  final Pairing? tailscale;

  Pairing withTailscale(Pairing remote) {
    if (!_address(host) ||
        !_address(remote.host, tailscale: true) ||
        remote.pin != pin ||
        remote.token == token ||
        !_opaque(remote.token, 43) ||
        remote.tailscale != null) {
      throw _invalid;
    }
    return Pairing._(host, pin, token, remote);
  }

  factory Pairing.decode(String data) {
    final Object? decoded = jsonDecode(data);
    if (decoded is! Map<String, Object?>) throw _invalid;
    if (decoded case {
      'version': 1,
      'host': String host,
      'pin': String pin,
      'token': String token,
    }) {
      if (_address(host) && _opaque(pin, 43) && _opaque(token, 43)) {
        final local = Pairing(host, pin, token);
        if (!decoded.containsKey('tailscale')) return local;
        if (decoded['tailscale'] case {
          'host': String address,
          'token': String grant,
        }) {
          return local.withTailscale(Pairing(address, pin, grant));
        }
      }
    }
    throw _invalid;
  }
  String encode() => jsonEncode({
    'version': 1,
    'host': host,
    'pin': pin,
    'token': token,
    if (tailscale case final remote?)
      'tailscale': {'host': remote.host, 'token': remote.token},
  });
}

sealed class Frame {}

class Grant extends Frame {
  Grant(this.token);
  final String token;
}

class Removed extends Frame {}

typedef PanelItem = ({String id, String kind, String title, String body});

class PanelPage extends Frame {
  PanelPage(this.items, this.next);
  final List<PanelItem> items;
  final int? next;
}

class Receipt extends Frame {
  Receipt(this.operation, this.task);
  final String operation;
  final Progress? task;
}

class Accepted extends Frame {
  Accepted(this.ref);
  final String ref;
}

typedef BotGroup = ({String kind, String? name, List<String> ids});

List<BotGroup> _groups(Object? input, int total, Iterable<String> bots) {
  if (input is! List<Object?> || input.length > total) throw _invalid;
  final seen = <String>{};
  final groups = <BotGroup>[];
  for (final item in input) {
    if (item is! Map<String, dynamic>) throw _invalid;
    final kind = item['kind'];
    final name = item['name'];
    final ids = item['ids'];
    if (kind is! String ||
        ids is! List<Object?> ||
        ids.isEmpty ||
        ids.length > total) {
      throw _invalid;
    }
    if (kind == 'section') {
      if (item.length != 3 || name is! String || name.length > 80) {
        throw _invalid;
      }
    } else if (item.length != 2 ||
        !const {'pinned', 'other', 'archived', 'hidden'}.contains(kind)) {
      throw _invalid;
    }
    for (final id in ids) {
      if (id is! String || !_identifier.hasMatch(id) || !seen.add(id)) {
        throw _invalid;
      }
    }
    groups.add((
      kind: kind,
      name: name is String ? name : null,
      ids: List<String>.unmodifiable(ids),
    ));
  }
  if (seen.length != total || !seen.containsAll(bots)) throw _invalid;
  return List.unmodifiable(groups);
}

class Snapshot extends Frame {
  Snapshot(
    this.sequence,
    this.bots, [
    this.session,
    this.profiles = const {},
    this.groups = const [],
  ]);
  final List<BotGroup> groups;
  final Map<String, Bot> profiles;
  final Session? session;
  final int sequence;
  final Map<String, String> bots;
}

class SessionBatch extends Frame {
  SessionBatch(this.offset, this.total, this.snapshot, this.protocol);
  final int protocol;
  final int offset;
  final int total;
  final Snapshot snapshot;
}

enum Problem implements Exception {
  invalid,
  upgrade,
  revoked,
  expired,
  denied,
  offline,
  busy,
  identity,
  storage,
  duplicate,
  camera,
  cameraBusy,
  permission,
}

class Failure extends Frame {
  Failure(this.error);
  final Problem error;
}

Frame parseFrame(Object? input) {
  if (input is! Map<String, dynamic>) throw _invalid;
  switch (input) {
    case {'kind': 'page', 'items': List<Object?> rows, 'next': final next}
        when input.length == 3 &&
            rows.length <= 200 &&
            (next == null ||
                next is int && next > 0 && next <= 9007199254740991):
      return PanelPage([
        for (final row in rows)
          if (row
              case {
                'id': String id,
                'kind': String kind,
                'title': String title,
                'body': String body,
              }
              when row is Map<String, dynamic> &&
                  row.length == 4 &&
                  id.isNotEmpty &&
                  id.length <= 256 &&
                  kind.isNotEmpty &&
                  kind.length <= 100 &&
                  title.length <= 2000 &&
                  body.length <= 120000)
            (id: id, kind: kind, title: title, body: body)
          else
            throw _invalid,
      ], next as int?);
    case {'kind': 'error', 'error': String error} when input.length == 2:
      for (final known in [
        Problem.invalid,
        Problem.upgrade,
        Problem.revoked,
        Problem.expired,
        Problem.denied,
        Problem.offline,
        Problem.busy,
      ]) {
        if (known.name == error) return Failure(known);
      }
      throw _invalid;
    case {'kind': 'receipt', 'operation': String operation, 'task': final task}
        when input.length == 3 && RegExp(r'^[a-f0-9]{32}$').hasMatch(operation):
      return Receipt(operation, task == null ? null : progress(task));
    case {'kind': 'accepted', 'ref': String ref}
        when input.length == 2 && ref.isNotEmpty && ref.length <= 100:
      return Accepted(ref);
    case {
          'kind': 'session',
          'protocol': 2 || 3 || 4 || 5 || 6 || 7,
          'seq': int sequence,
          'bots': List<Object?> rows,
          'grant': String _,
          'permissions': List<Object?> _,
          'threads': List<Object?> threads,
        }
        when input.length ==
            switch (input['protocol']) {
              2 => 7,
              5 => 9,
              6 || 7 => input.containsKey('groups') ? 10 : 9,
              _ => 8,
            }:
      final snapshot = parseFrame({
        'kind': 'bots',
        'protocol': 1,
        'botNames': 1,
        'seq': sequence,
        'bots': rows,
      });
      if (snapshot is! Snapshot) throw _invalid;
      final protocol = input['protocol'];
      final batch = input['batch'];
      final session = decodeSession(input, snapshot.bots.keys);
      List<BotGroup> groups = const [];
      final history = session.permissions.contains('history');
      if (protocol == 6 && !history) throw _invalid;
      if (batch case {'offset': 0, 'total': int total}
          when history && (protocol == 6 || protocol == 7)) {
        groups = _groups(input['groups'], total, snapshot.bots.keys);
      } else if (input.containsKey('groups')) {
        throw _invalid;
      }
      final part = Snapshot(sequence, snapshot.bots, session, {
        for (final item in threads)
          if (item case {
            'id': String id,
            'profile': {
              'level': int level,
              'color': String color,
              'shape': String shape,
            },
          })
            id: Bot(
              id,
              snapshot.bots[id]!,
              switch (shape) {
                'clover' => 0,
                'blob' => 2,
                _ => 1,
              },
              null,
              level,
              0xff000000 | int.parse(color.substring(1), radix: 16),
            ),
      }, groups);
      if (protocol is! int || protocol < 5) return part;
      if (batch case {'offset': int offset, 'total': int total}
          when batch is Map<String, dynamic> &&
              batch.length == 2 &&
              offset >= 0 &&
              total <= _maxBots &&
              offset + rows.length <= total &&
              (rows.isNotEmpty || total == 0) &&
              part.session?.permissions.contains('read') == true) {
        return SessionBatch(offset, total, part, protocol);
      }
      throw _invalid;
    case {'kind': 'removed'} when input.length == 1:
      return Removed();
    case {'kind': 'grant', 'protocol': 1, 'botNames': 1, 'token': String token}
        when input.length == 4 && _opaque(token, 43):
      return Grant(token);
    case {
          'kind': 'bots',
          'protocol': 1,
          'botNames': 1,
          'seq': int sequence,
          'bots': List<Object?> rows,
        }
        when input.length == 5 &&
            sequence >= 0 &&
            sequence <= 9007199254740991 &&
            rows.length <= _maxBots:
      final names = <String, String>{};
      for (final row in rows) {
        if (row case {'id': String id, 'name': String name}
            when row is Map<String, dynamic> &&
                row.length == 2 &&
                _identifier.hasMatch(id) &&
                name.isNotEmpty &&
                name.length <= 40 &&
                !names.containsKey(id)) {
          names[id] = name;
        } else {
          throw _invalid;
        }
      }
      return Snapshot(sequence, Map.unmodifiable(names));
    default:
      throw _invalid;
  }
}
