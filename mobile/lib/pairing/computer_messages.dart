part of 'computer_link.dart';

class MessageChanged implements Exception {}

extension ComputerMessages on ComputerLink {
  Thread openChat(Bot bot) {
    final thread = _computer!.thread(bot)..open();
    final last = thread.history.lastOrNull?.sequence;
    if (last != null && _identity != null) {
      store?.setOption('read/$_identity/${bot.id}', '$last');
    }
    return thread;
  }

  void edit(String id, String text) {
    final identity = _identity;
    if (identity == null || _pairing == null) return;
    if (_sendingDraft == id) _sendingDraft = null;
    _computer?.thread(Bot(id, '')).draft = text;
    store?.editRemote(identity, id, text);
  }

  String queued(String id) => _identity == null
      ? ''
      : store?.remoteDraft('$_identity/queued', id) ?? '';
  bool waiting(String id) => _liveQueue.contains(id);
  void enqueue(String id) {
    final draft = computer?.thread(Bot(id, '')).draft ?? '';
    if (_identity == null ||
        store == null ||
        !can('send') ||
        session?.recipient == null ||
        draft.trim().isEmpty ||
        session?.threads[id]?.reply == null) {
      throw Problem.invalid;
    }
    final text = [if (queued(id).isNotEmpty) queued(id), draft].join('\n');
    if (text.length > 2000) throw Problem.invalid;
    store!.editRemote('$_identity/queued', id, text);
    edit(id, '');
    _liveQueue.add(id);
    _changed();
  }

  void cancelQueue(String id) {
    _liveQueue.remove(id);
    final text = queued(id);
    final draft = computer?.thread(Bot(id, '')).draft ?? '';
    if (text.isNotEmpty) {
      edit(id, [text, if (draft.isNotEmpty) draft].join('\n'));
      store?.editRemote('$_identity/queued', id, '');
    }
    _changed();
  }

  Future<void> _drain() async {
    if (acting || !can('send') || session?.recipient == null) return;
    final idle = _liveQueue
        .where(
          (id) =>
              session?.threads[id] != null &&
              session?.threads[id]?.reply == null,
        )
        .firstOrNull;
    if (idle == null) return;
    _liveQueue.remove(idle);
    try {
      await send(idle, fromQueue: true);
    } on Exception {
      _changed();
    }
  }

  Iterable<OutgoingMessage> outgoing(String id) => _outgoing[id] ?? const [];

  Iterable<({String text, String operation, String key})> unconfirmed(
    String id,
  ) sync* {
    final identity = _identity;
    final database = store;
    if (identity == null ||
        database == null ||
        !can('send') ||
        !names.containsKey(id) ||
        acting) {
      return;
    }
    final draft = computer?.thread(Bot(id, '')).draft;
    for (final saved in database.pendingMessages(identity, id, id)) {
      if (saved.delivery != identity) continue;
      if (jsonDecode(saved.request) case {'text': String text}
          when text != draft) {
        yield (text: text, operation: saved.operation, key: saved.key);
      }
    }
  }

  void discardMessage(String key, String operation) {
    final identity = _identity;
    if (identity == null || acting) return;
    store?.received(identity, key, operation, null);
    _changed();
  }

  void _reconcile(String id, Thread current, List<Message> messages) {
    final pending = _outgoing[id];
    if (pending == null) return;
    final previous = current.history.lastOrNull?.sequence ?? 0;
    for (final row in messages) {
      if (!row.isUser || row.sequence <= previous) continue;
      final index = pending.indexWhere(
        (item) => row.sequence > item._after && row.text == item.text,
      );
      if (index >= 0) pending.removeAt(index);
    }
    if (messages.length == maxRecentMessages) {
      pending.removeWhere(
        (item) => item._accepted && item._after < messages.first.sequence,
      );
    }
    if (pending.isEmpty) _outgoing.remove(id);
  }

  Future<void> send(
    String id, {
    int? quote,
    String? taskQuote,
    bool historical = false,
    bool fromQueue = false,
    bool free = false,
    Question? question,
    String? answer,
  }) async {
    final target = _computer;
    final identity = _identity;
    final database = store;
    if (target == null || identity == null || database == null || _acting) {
      throw Problem.offline;
    }
    final thread = target.thread(Bot(id, ''));
    final text = fromQueue ? queued(id) : answer ?? thread.draft;
    final delivery = fromQueue ? '$identity/queued' : identity;
    if (text.trim().isEmpty || text.length > 2000) throw Problem.invalid;
    final action = <String, Object>{
      'kind': question == null ? 'send' : 'answer',
      'botId': id,
      'text': text,
      'quote': ?quote,
      'taskQuote': ?taskQuote,
      if (historical) 'historical': true,
      if (free) 'free': true,
      if (can('execute'))
        'desktop': true
      else if (question == null && can('core'))
        'useDuty': true,
      if (question != null) ...{'seq': question.seq, 'at': question.at},
    };
    if (session?.allows(action) != true) throw Problem.denied;
    final request = jsonEncode(action);
    final kind = question != null
        ? '$id/answer'
        : taskQuote != null
        ? '$id/task'
        : id;
    final nextOperation = operationId();
    var key = kind == id && !fromQueue ? '$id/$nextOperation' : kind;
    for (final saved in database.pendingMessages(identity, id, kind)) {
      if (saved.request == request && saved.delivery == delivery) {
        key = saved.key;
        continue;
      }
      final previous = jsonDecode(saved.request);
      if (previous is Map<String, dynamic> &&
          previous['text'] == text &&
          previous['seq'] == action['seq'] &&
          (previous['desktop'] == true || can('execute'))) {
        throw MessageChanged();
      }
    }
    final operation = database.operation(delivery, key, request, nextOperation);
    final alreadyVisible =
        operation != nextOperation &&
        thread.history.any((row) => row.isUser && row.text == text);
    final pending = _outgoing.putIfAbsent(id, () => []);
    final outgoing = OutgoingMessage(
      text,
      thread.history.lastOrNull?.sequence ?? 0,
    );
    if (!alreadyVisible) pending.add(outgoing);
    if (!fromQueue && answer == null) {
      _sendingDraft = id;
      thread.load('', thread.history);
    }
    try {
      final response = await act({...action, 'operation': operation});
      if (response is! Accepted) throw Problem.invalid;
      outgoing._accepted = true;
      if (pending.length > maxRecentMessages) pending.removeAt(0);
    } on Exception {
      pending.remove(outgoing);
      if (_sendingDraft == id) {
        _sendingDraft = null;
        if (!_disposed) thread.load(text, thread.history);
      }
      _changed();
      rethrow;
    }
    final clear = fromQueue || _sendingDraft == id;
    if (_sendingDraft == id) _sendingDraft = null;
    database.received(
      delivery,
      key,
      operation,
      clear ? (id: id, text: text) : null,
    );
    if (question != null) database.markGuide('decide');
    _changed();
  }
}
