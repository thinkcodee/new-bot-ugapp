part of 'phone_store.dart';

typedef Target = ({String pin, String grant, String bot, String label});

typedef Handoff = ({
  String operation,
  String origin,
  int? anchor,
  Target target,
  String text,
  Progress? task,
  bool requestedStop,
});

bool isPending(Handoff item) =>
    item.task == null ||
    item.task?.status == 'running' ||
    item.task?.status == 'waiting';

final class HandoffStore {
  HandoffStore(this._store);
  final PhoneStore _store;
  Database get _database => _store._database;

  void create() => _database.execute('''
    CREATE TABLE handoffs(
      operation TEXT PRIMARY KEY, origin TEXT NOT NULL REFERENCES bots(id),
      pin TEXT NOT NULL, grantId TEXT NOT NULL, bot TEXT NOT NULL, label TEXT NOT NULL,
      body TEXT NOT NULL, progress TEXT, requestedStop INTEGER NOT NULL DEFAULT 0,
      pending INTEGER NOT NULL DEFAULT 1
    );
    CREATE INDEX outstanding ON handoffs(pending);
    CREATE INDEX by_origin ON handoffs(origin);
  ''');

  bool insert(
    String operation,
    String origin,
    Target target,
    String text, {
    int? anchor,
    Map<String, String> selected = const {},
  }) {
    if (anchor != null &&
        _database.select('SELECT seq FROM messages WHERE bot=? AND seq=?', [
          origin,
          anchor,
        ]).isEmpty) {
      return false;
    }
    if (selected.length > 4 ||
        selected.entries.any(
          (pair) =>
              pair.key.length > 300 ||
              pair.value.isEmpty ||
              !text.contains(pair.value),
        )) {
      return false;
    }
    var inserted = false;
    _store._transaction(() {
      _database.execute(
        '''
      INSERT INTO handoffs(operation,origin,pin,grantId,bot,label,body,anchor)
      VALUES(?,?,?,?,?,?,?,COALESCE(?, (SELECT MAX(seq) FROM messages WHERE bot=?),0)) ON CONFLICT(operation) DO NOTHING
    ''',
        [
          operation,
          origin,
          target.pin,
          target.grant,
          target.bot,
          target.label,
          text,
          anchor,
          origin,
        ],
      );
      inserted = _database.updatedRows == 1;
      if (inserted && selected.isNotEmpty) {
        _store.setOption('excerpts/$operation', jsonEncode(selected));
      }
      if (inserted && anchor != null) {
        _database.execute("INSERT OR REPLACE INTO options VALUES(?,?)", [
          'linked/$operation',
          '$anchor',
        ]);
      }
    });
    return inserted;
  }

  void stopping(String operation) => _database.execute(
    'UPDATE handoffs SET requestedStop=1 WHERE operation=? AND pending=1',
    [operation],
  );

  void save(String operation, Progress task) {
    final data = jsonEncode({
      'id': task.id,
      'title': task.title,
      'status': task.status,
      'step': task.step,
      'stopping': task.stopping,
      'result': task.result,
    });
    _store._transaction(() {
      _database.execute(
        'UPDATE handoffs SET progress=?,pending=? WHERE operation=? AND pending=1 AND progress IS NOT ?',
        [
          data,
          task.status == 'running' || task.status == 'waiting' ? 1 : 0,
          operation,
          data,
        ],
      );
      if (_database.updatedRows > 0) {
        _store.setOption(
          'updated/$operation',
          '${DateTime.now().millisecondsSinceEpoch}',
        );
        _store.setOption('tracked/${task.id}/$operation', '1');
      }
    });
  }

  void _erase(String origin, {String? operation}) {
    const scope = 'origin=? AND (? IS NULL OR operation=?)';
    final values = [origin, operation, operation];
    for (final field in const ['excerpts', 'linked', 'paused', 'updated']) {
      _database.execute(
        "DELETE FROM options WHERE key IN (SELECT ? || operation FROM handoffs WHERE $scope)",
        ['$field/', ...values],
      );
    }
    _database.execute("""
      DELETE FROM options WHERE key GLOB 'tracked/*/*'
      AND substr(key,9+instr(substr(key,9),'/')) IN
        (SELECT operation FROM handoffs WHERE $scope)
    """, values);
    _database.execute('DELETE FROM handoffs WHERE $scope', values);
  }

  void discardPaused(String operation) => _store._transaction(() {
    final item = receipt(operation);
    if (item == null || !isPending(item) || follows(operation)) {
      throw const FormatException();
    }
    _erase(item.origin, operation: operation);
  });

  bool follows(String operation) => _database.select(
    "SELECT 1 FROM handoffs WHERE operation=? AND NOT EXISTS(SELECT 1 FROM options WHERE key='paused/'||operation)",
    [operation],
  ).isNotEmpty;

  void follow(String operation, bool enabled) {
    if (enabled) {
      _database.execute("DELETE FROM options WHERE key=?", [
        'paused/$operation',
      ]);
    } else {
      _database.execute(
        "INSERT OR REPLACE INTO options(key,value) SELECT 'paused/'||operation,'1' FROM handoffs WHERE operation=? AND pending=1",
        [operation],
      );
    }
  }

  Handoff? receipt(String operation) => _database
      .select('SELECT * FROM handoffs WHERE operation=?', [operation])
      .map(_read)
      .firstOrNull;
  List<Handoff> atMessage(String bot, int seq) => _database
      .select(
        "SELECT * FROM handoffs WHERE origin=? AND anchor=? AND EXISTS(SELECT 1 FROM options WHERE key='linked/'||operation)",
        [bot, seq],
      )
      .map(_read)
      .toList();
  bool linked(Handoff item) =>
      item.anchor != null &&
      _database.select("SELECT 1 FROM options WHERE key=?", [
        'linked/${item.operation}',
      ]).isNotEmpty;
  List<Handoff> pending() => _database
      .select(
        "SELECT * FROM handoffs WHERE pending=1 AND NOT EXISTS(SELECT 1 FROM options WHERE key='paused/'||operation)",
      )
      .map(_read)
      .toList();
  Map<String, String> excerpts(String operation) {
    final source = _store.option('excerpts/$operation');
    if (source == null) return {};
    try {
      final selected = jsonDecode(source);
      if (selected is Map) {
        return {
          for (final pair in selected.entries)
            if (pair.key is String && pair.value is String)
              pair.key as String: pair.value as String,
        };
      }
    } on FormatException {
      return {};
    }
    return {};
  }

  int? updated(String operation) =>
      int.tryParse(_store.option('updated/$operation') ?? '');
  bool hasPending(String origin) => _database.select(
    'SELECT 1 FROM handoffs WHERE origin=? AND pending=1 LIMIT 1',
    [origin],
  ).isNotEmpty;
  List<Handoff> forBot(String origin, {int offset = 0, int limit = 40}) =>
      _database
          .select(
            'SELECT * FROM handoffs WHERE origin=? ORDER BY rowid DESC LIMIT ? OFFSET ?',
            [origin, limit, offset],
          )
          .map(_read)
          .toList();
  List<Handoff> recent({int limit = 40, int offset = 0}) => _database
      .select('SELECT * FROM handoffs ORDER BY rowid DESC LIMIT ? OFFSET ?', [
        limit,
        offset,
      ])
      .map(_read)
      .toList();
  bool tracks(String pin, String grant, String bot, String task) => _database
      .select(
        '''SELECT 1 FROM handoffs WHERE pin=? AND grantId=? AND bot=? AND operation IN
       (SELECT substr(key,length(?)+1) FROM options WHERE key>=? AND key<?) LIMIT 1''',
        [
          pin,
          grant,
          bot,
          'tracked/$task/',
          'tracked/$task/',
          'tracked/$task/\uffff',
        ],
      )
      .isNotEmpty;

  Handoff _read(Row row) {
    if (row case {
      'operation': String operation,
      'origin': String origin,
      'pin': String pin,
      'grantId': String grant,
      'bot': String bot,
      'label': String label,
      'body': String text,
      'progress': final saved,
      'requestedStop': int stop,
    }) {
      return (
        operation: operation,
        origin: origin,
        anchor: row['anchor'] as int?,
        target: (pin: pin, grant: grant, bot: bot, label: label),
        text: text,
        task: saved is String ? progress(jsonDecode(saved)) : null,
        requestedStop: stop == 1,
      );
    }
    throw const FormatException('Invalid handoff');
  }
}
