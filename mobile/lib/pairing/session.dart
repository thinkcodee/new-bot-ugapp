import 'package:new_bot_mobile/devices/device.dart';

const maxRecentMessages = 16;

typedef Progress = ({
  String id,
  String title,
  String status,
  bool stopping,
  int step,
  String? result,
});
typedef Reply = ({String id, String text});
typedef SharedThread = ({
  List<Message> messages,
  List<Progress> tasks,
  List<Question> questions,
  Reply? reply,
});
typedef Session = ({
  String grant,
  String? recipient,
  Set<String> permissions,
  Map<String, SharedThread> threads,
});

extension SessionAccess on Session {
  bool allows(Map<String, Object> action) {
    final can = permissions.contains;
    if (!can('read') || !threads.containsKey(action['botId'])) return false;
    if (action.containsKey('text') && recipient == null) return false;
    if (action.containsKey('desktop') &&
        (!can('execute') ||
            action['desktop'] != true ||
            action.containsKey('useDuty') ||
            (action['kind'] != 'send' && action['kind'] != 'answer'))) {
      return false;
    }
    return switch (action['kind']) {
      'send' =>
        can('send') &&
            (can('history') ||
                (!action.containsKey('historical') &&
                    !action.containsKey('taskQuote'))) &&
            (!action.containsKey('useDuty') || can('core')),
      'answer' =>
        can('decide') &&
            can('send') &&
            (!action.containsKey('free') || can('history')),
      'ignore' => can('decide'),
      'restore' => can('decide') && can('history'),
      'stopTask' => can('stopTask'),
      'stopReply' => can('stopReply'),
      'lookup' => can('handoff'),
      'handoff' => _allowsHandoff(action),
      'amend' => can('amend'),
      'weekly' =>
        recipient != null &&
            ['routines', 'core', 'materials', 'reports', 'handoff'].every(can),
      'toggle' => can('routines'),
      'inspect' => switch (action['section']) {
        'source' => can('history') && can('core') && can('materials'),
        'task' ||
        'tasks' ||
        'message' ||
        'questions' ||
        'history' => can('history'),
        'file' || 'app' || 'versions' || 'materials' => can('materials'),
        'routines' || 'web' || 'core' => can(action['section']),
        _ => false,
      },
      _ => false,
    };
  }

  bool _allowsHandoff(Map<String, Object> action) {
    final can = permissions.contains;
    if (!can('handoff')) return false;
    final origin = action['origin'];
    if (origin != null && (!can('team') || !threads.containsKey(origin))) {
      return false;
    }
    final work = action['work'];
    if (work == null) return true;
    if (work is! Map<String, Object?> || !can('core') || !can('reports')) {
      return false;
    }
    if (work.containsKey('search') && !can('web')) return false;
    final files = work['files'];
    return files is List<Object?> && (files.isEmpty || can('materials'));
  }
}

const _invalid = FormatException('Invalid session');
const _extra = {
  'history',
  'core',
  'materials',
  'amend',
  'routines',
  'reports',
  'web',
  'team',
};
const _permissions = {
  ..._extra,
  'read',
  'send',
  'execute',
  'stopReply',
  'stopTask',
  'decide',
  'handoff',
};
const _statuses = {
  'waiting',
  'running',
  'done',
  'failed',
  'stopped',
  'interrupted',
};

Session decodeSession(Map<String, dynamic> data, Iterable<String> bots) {
  final work = const {4, 5, 6, 7}.contains(data['protocol']);
  final modern = data['protocol'] == 3 || work;
  if (modern != data.containsKey('recipient')) throw _invalid;
  final recipient = data['recipient'] == null
      ? null
      : _text(data['recipient'], 512);
  final grant = _text(data['grant'], 100);
  if (!RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89aAbB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
  ).hasMatch(grant)) {
    throw _invalid;
  }
  final permissions = <String>{};
  for (final value in _list(data['permissions'], _permissions.length)) {
    if (value is! String ||
        !_permissions.contains(value) ||
        !permissions.add(value)) {
      throw _invalid;
    }
  }
  if (!work && permissions.any(_extra.contains)) throw _invalid;
  if (permissions.contains('handoff') && !modern) throw _invalid;
  if (permissions.contains('execute') &&
      (data['protocol'] != 7 || !permissions.contains('send'))) {
    throw _invalid;
  }
  if (permissions.isNotEmpty && !permissions.contains('read')) throw _invalid;
  final threads = <String, SharedThread>{};
  for (final item in _list(data['threads'], 8)) {
    final row = _fields(
      item,
      work && item is Map<String, dynamic> && item.containsKey('profile')
          ? 6
          : 5,
    );
    if (row.containsKey('profile')) {
      final profile = _fields(row['profile'], 3);
      if (!work ||
          !permissions.contains('history') ||
          !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(_text(profile['color'], 7)) ||
          _positive(profile['level']) > 99) {
        throw _invalid;
      }
      _text(profile['shape'], 100);
    }
    final id = _text(row['id'], 40);
    if (!bots.contains(id) ||
        threads.containsKey(id) ||
        !permissions.contains('read')) {
      throw _invalid;
    }
    final messages = <Message>[];
    for (final value in _list(row['messages'], maxRecentMessages)) {
      final message = _fields(value, 3);
      final seq = _positive(message['seq']);
      if (seq <= (messages.lastOrNull?.sequence ?? 0)) throw _invalid;
      messages.add((
        id: '$seq',
        sequence: seq,
        text: _text(message['text']),
        isUser: _bool(message['isUser']),
        at: null,
        model: null,
      ));
    }
    final reply = row['reply'] == null ? null : _fields(row['reply'], 2);
    threads[id] = (
      messages: messages,
      tasks: _list(row['tasks'], 6).map(progress).toList(),
      questions: _list(row['questions'], maxQuestions).map(_question).toList(),
      reply: reply == null
          ? null
          : (
              id: _text(reply['id'], 100),
              text: reply['text'] == '' ? '' : _text(reply['text']),
            ),
    );
  }
  if (permissions.contains('read') && threads.length != bots.length) {
    throw _invalid;
  }
  return (
    grant: grant,
    recipient: recipient,
    permissions: permissions,
    threads: threads,
  );
}

Progress progress(Object? value) {
  final task = _fields(value, 6);
  final status = _text(task['status']);
  if (!_statuses.contains(status)) throw _invalid;
  return (
    id: _text(task['id'], 100),
    title: _text(task['title']),
    status: status,
    stopping: _bool(task['stopping']),
    step: task['step'] is int && task['step'] == 0
        ? 0
        : _positive(task['step']),
    result: task['result'] == null ? null : _text(task['result']),
  );
}

Question _question(Object? value) {
  final row = _fields(value, 4);
  final answers = _list(row['answers'], 4).map((item) => _text(item)).toList();
  if (answers.isEmpty) throw _invalid;
  return (
    seq: _positive(row['seq']),
    at: _positive(row['at']),
    text: _text(row['text']),
    answers: answers,
  );
}

Map<String, dynamic> _fields(Object? value, int count) {
  if (value is Map<String, dynamic> && value.length == count) return value;
  throw _invalid;
}

List<Object?> _list(Object? value, int count) {
  if (value is List<Object?> && value.length <= count) return value;
  throw _invalid;
}

String _text(Object? value, [int limit = 2000]) {
  if (value is String && value.isNotEmpty && value.length <= limit) {
    return value;
  }
  throw _invalid;
}

int _positive(Object? value) {
  if (value is int && value > 0 && value <= 9007199254740991) return value;
  throw _invalid;
}

bool _bool(Object? value) {
  if (value is bool) return value;
  throw _invalid;
}
