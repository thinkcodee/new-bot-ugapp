part of 'phone_store.dart';

typedef MatchRow = ({String bot, int seq, String text});

extension Conversation on PhoneStore {
  Iterable<({String delivery, String key, String request, String operation})>
  pendingMessages(String identity, String id, String key) sync* {
    final rows = _database.select(
      '''
      SELECT identity,bot,request,operation FROM remote
      WHERE identity IN (?,?) AND request IS NOT NULL
        AND (bot IN (?,?) OR bot=? || '/' || operation)
      ORDER BY rowid DESC
      ''',
      [identity, '$identity/queued', id, key, id],
    );
    for (final row in rows) {
      if (row case {
        'identity': String delivery,
        'bot': String bot,
        'request': String request,
        'operation': String operation,
      }) {
        yield (
          delivery: delivery,
          key: bot,
          request: request,
          operation: operation,
        );
      }
    }
  }

  // Keep snippets small even when the match is in a long imported document.
  List<MatchRow> searchMessages(
    List<String> bots,
    String query, {
    int? before,
    bool library = false,
    int? floor,
  }) {
    if (query.trim().isEmpty || bots.isEmpty) return [];
    final column = library ? 'id' : 'seq';
    final table = library ? 'notes' : 'messages';
    final marks = List.filled(bots.length, '?').join(',');
    return [
      for (final row in _database.select(
        '''
        SELECT bot,$column AS number,substr(body,max(1,instr(lower(body),lower(?))-30),132) AS preview
        FROM $table WHERE bot IN ($marks)
        ${before == null ? '' : 'AND $column<?'} ${floor == null ? '' : 'AND $column>=?'}
        AND instr(lower(body),lower(?))>0 ORDER BY $column DESC LIMIT 30
      ''',
        [query, ...bots, ?before, ?floor, query],
      ))
        (
          bot: row['bot'] as String,
          seq: row['number'] as int,
          text: row['preview'] as String,
        ),
    ];
  }

  Future<List<MatchRow>> matchPage(
    List<String> bots,
    String query,
    bool Function() cancelled, {
    int? before,
    bool library = false,
  }) async {
    final source = library ? 'notes' : 'messages';
    final id = library ? 'id' : 'seq';
    final found = <MatchRow>[];
    while (!cancelled()) {
      final last = _database.select(
        "SELECT max($id) AS end FROM $source ${before == null ? '' : 'WHERE $id<?'}",
        [?before],
      ).single['end'];
      if (last is! int) break;
      final floor = last - 199;
      found.addAll(
        searchMessages(
          bots,
          query,
          before: before,
          library: library,
          floor: floor,
        ),
      );
      if (found.length >= 30 || floor <= 1) break;
      before = floor;
      await Future<void>.delayed(Duration.zero);
    }
    return found.take(30).toList();
  }

  List<MatchRow> latestNotes(List<String> bots) {
    if (bots.isEmpty) return [];
    final marks = List.filled(bots.length, '?').join(',');
    return [
      for (final row in _database.select(
        "SELECT bot,id,substr(body,1,100) AS text FROM notes WHERE bot IN ($marks) AND kind='note' ORDER BY id DESC LIMIT 3",
        bots,
      ))
        (
          bot: row['bot'] as String,
          seq: row['id'] as int,
          text: row['text'] as String,
        ),
    ];
  }

  Note? note(String bot, int id) {
    final row = _database.select('SELECT * FROM notes WHERE bot=? AND id=?', [
      bot,
      id,
    ]).firstOrNull;
    return row == null
        ? null
        : (
            id: id,
            kind: row['kind'] as String,
            body: row['body'] as String,
            at: row['at'] as int,
          );
  }

  List<Message> around(String bot, int seq) {
    if (_database.select('SELECT 1 FROM messages WHERE bot=? AND seq=?', [
      bot,
      seq,
    ]).isEmpty) {
      return [];
    }
    return [
      ...history(bot, before: seq, limit: 16),
      for (final row in _database.select(
        'SELECT * FROM messages WHERE bot=? AND seq>=? ORDER BY seq LIMIT 17',
        [bot, seq],
      ))
        _message(row),
    ];
  }

  List<String> get searches {
    try {
      final value = jsonDecode(option('recentTerms') ?? '[]');
      if (value is List) return value.whereType<String>().take(8).toList();
    } on FormatException {
      return [];
    }
    return [];
  }

  void rememberSearch(String query) {
    if (query.length <= 120 && query.isNotEmpty) {
      setOption(
        'recentTerms',
        jsonEncode({query, ...searches}.take(8).toList()),
      );
    }
  }
}
