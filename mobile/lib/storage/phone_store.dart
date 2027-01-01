import 'dart:io';

import 'dart:convert';

import 'package:new_bot_mobile/pairing/session.dart';
import 'package:new_bot_mobile/runtime/ask_user.dart';

import 'package:new_bot_mobile/devices/device.dart';
import 'package:sqlite3/sqlite3.dart';

part 'handoff_store.dart';
part 'conversation.dart';
part 'questions.dart';
part 'note_backup.dart';
part 'erasure.dart';

const _initialBots =
    "INSERT INTO bots(id,name,draft) VALUES ('chief','',''),('secretary','','');";

class NewerDatabase implements Exception {}

typedef UsageBucket = ({String bot, int bucket, bool? task, int count});

typedef Profile = ({
  String id,
  String name,
  String draft,
  String duty,
  String memory,
});

final class PhoneStore {
  PhoneStore._(this._database, this._path);
  final String _path;
  final Database _database;
  late final handoffs = HandoffStore(this);

  factory PhoneStore.open(String path) {
    final database = sqlite3.open(path);
    final store = PhoneStore._(database, path);
    try {
      final version = database.userVersion;
      if (version > 7) throw NewerDatabase();
      if (version == 0 &&
          database
              .select("SELECT name FROM sqlite_master WHERE type='table'")
              .isNotEmpty) {
        throw const FormatException('Unrecognized database');
      }
      if (version < 7) {
        if (version > 0) {
          final target = File('$path.v$version');
          final backup = File(
            '${target.path}.${DateTime.now().microsecondsSinceEpoch}',
          );
          database.execute('VACUUM INTO ?', [backup.path]);
          if (!target.existsSync()) backup.renameSync(target.path);
        }
        store._transaction(() {
          if (version < 2) {
            if (version == 0) {
              database.execute("""
              CREATE TABLE bots(id TEXT PRIMARY KEY,name TEXT NOT NULL,draft TEXT NOT NULL);
              $_initialBots
            """);
            }
            database.execute("""
            ALTER TABLE bots ADD COLUMN duty TEXT NOT NULL DEFAULT '';
            ALTER TABLE bots ADD COLUMN memory TEXT NOT NULL DEFAULT '';
            CREATE TABLE messages(seq INTEGER PRIMARY KEY, bot TEXT NOT NULL REFERENCES bots(id), sender INTEGER NOT NULL, body TEXT NOT NULL);
            CREATE INDEX by_bot ON messages(bot,seq);
            CREATE TABLE preferences(id INTEGER PRIMARY KEY CHECK(id=1), language TEXT);
            INSERT INTO preferences VALUES(1,NULL);
          """);
            if (store.bots.isEmpty) throw const FormatException('Missing bots');
          }
          if (version < 5) {
            if (version < 3) {
              database.execute("""
            CREATE TABLE remote(identity TEXT,bot TEXT,body TEXT NOT NULL,operation TEXT,request TEXT,PRIMARY KEY(identity,bot));
            CREATE TABLE labels(pin TEXT PRIMARY KEY,name TEXT NOT NULL);
          """);
            }
            if (version < 4) store.handoffs.create();
            database.execute('''
          CREATE TABLE notes(id INTEGER PRIMARY KEY AUTOINCREMENT,bot TEXT REFERENCES bots(id),kind TEXT NOT NULL,body TEXT NOT NULL,at INTEGER NOT NULL);
          CREATE INDEX my_notes ON notes(bot,id);
          CREATE TABLE options(key TEXT PRIMARY KEY,value TEXT NOT NULL);
          ALTER TABLE handoffs ADD COLUMN anchor INTEGER;
          ALTER TABLE messages ADD COLUMN at INTEGER;
          ''');
          }
          if (version < 6) {
            database.execute('''
            ALTER TABLE messages ADD COLUMN task INTEGER;
            CREATE INDEX recent_tasks ON messages(seq) WHERE task=1;
            CREATE INDEX completed_usage ON messages(at,bot,task) WHERE sender=0;
          ''');
          }
          if (version >= 2) {
            database.execute('ALTER TABLE preferences DROP COLUMN allowed');
          }
          database.execute('ALTER TABLE messages ADD COLUMN model TEXT');
          if (version == 0) store.setOption('welcome', 'new');
          database.userVersion = 7;
        });
      }
      database.execute('PRAGMA foreign_keys=ON');
      database.execute('PRAGMA secure_delete=ON');
      return store;
    } catch (_) {
      database.close();
      rethrow;
    }
  }

  void _transaction(void Function() work) {
    _database.execute('BEGIN IMMEDIATE');
    try {
      work();
      _database.execute('COMMIT');
    } catch (_) {
      _database.execute('ROLLBACK');
      rethrow;
    }
  }

  List<Profile> get bots => [
    for (final row in _database.select('SELECT * FROM bots ORDER BY rowid'))
      if (row case {
        'id': String id,
        'name': String name,
        'draft': String draft,
        'duty': String duty,
        'memory': String memory,
      })
        (id: id, name: name, draft: draft, duty: duty, memory: memory)
      else
        throw const FormatException('Invalid bot'),
  ];

  void saveBot({
    required String id,
    required String name,
    required String duty,
    required String memory,
    Map<String, String> options = const {},
  }) => _transaction(() {
    options.forEach(setOption);
    if (id != 'chief' &&
        id != 'secretary' &&
        name.trim().isNotEmpty &&
        duty.trim().isNotEmpty) {
      markGuide('hire');
    }
    if (memory.trim().isNotEmpty) markGuide('memory');
    _database.execute(
      """
      INSERT INTO bots(id,name,draft,duty,memory) VALUES(?,?,'',?,?)
      ON CONFLICT(id) DO UPDATE SET name=excluded.name,duty=excluded.duty,memory=excluded.memory
    """,
      [id, name, duty, memory],
    );
  });

  void draft(String id, String text) =>
      _database.execute('UPDATE bots SET draft=? WHERE id=?', [text, id]);

  String? get language => switch (_database
      .select('SELECT language FROM preferences')
      .single['language']) {
    'en' => 'en',
    'zh' => 'zh',
    _ => null,
  };
  set language(String? value) => _database.execute(
    'UPDATE preferences SET language=? WHERE id=1',
    [value],
  );

  String? option(String key) =>
      _database.select('SELECT value FROM options WHERE key=?', [
            key,
          ]).firstOrNull?['value']
          as String?;
  void setOption(String key, String value) => _database.execute(
    'INSERT OR REPLACE INTO options VALUES(?,?)',
    [key, value],
  );
  bool guideDone(String step) => option('guide/$step') == 'done';
  void markGuide(String step) {
    if (!guideDone(step)) setOption('guide/$step', 'done');
  }

  void setOptions(Map<String, String> values) => _transaction(() {
    values.forEach(setOption);
  });
  List<Note> notes(String bot, {String query = '', String? kind}) => [
    for (final row in _database.select(
      'SELECT * FROM notes WHERE bot=? AND (? IS NULL OR kind=?) AND instr(lower(body),lower(?))>0 ORDER BY id DESC',
      [bot, kind, kind, query],
    ))
      (
        id: row['id'] as int,
        kind: row['kind'] as String,
        body: row['body'] as String,
        at: row['at'] as int,
      ),
  ];
  void keep(String bot, String text, {String kind = 'note'}) {
    if (text.trim().isEmpty ||
        text.length > 500000 ||
        !noteKinds.contains(kind)) {
      throw const FormatException();
    }
    _database.execute('INSERT INTO notes(bot,body,kind,at) VALUES(?,?,?,?)', [
      bot,
      text,
      kind,
      DateTime.now().millisecondsSinceEpoch,
    ]);
    if (kind == 'flow') markGuide('flow');
  }

  void removeNote(String bot, int id) => _transaction(() {
    _database.execute('DELETE FROM notes WHERE bot=? AND id=?', [bot, id]);
    if (_database.updatedRows == 1) setOption('summary/$bot', '');
  });
  int maxMarker(int value) {
    final saved = int.tryParse(option('messageHigh') ?? '0') ?? 0;
    return value > saved ? value : saved;
  }

  void removeMessages(String bot, Set<int> ids) => _transaction(() {
    setOption('summary/$bot', '');
    final high =
        _database.select('SELECT max(seq) AS last FROM messages').single['last']
            as int?;
    if (high != null && ids.contains(high)) {
      setOption('messageHigh', '${maxMarker(high)}');
    }
    final pending = questions(bot);
    if (pending.any((q) => ids.contains(q.seq))) {
      _saveQuestions(bot, pending.where((q) => !ids.contains(q.seq)).toList());
    }
    for (final seq in ids) {
      _database.execute(
        'UPDATE handoffs SET anchor=NULL WHERE origin=? AND anchor=?',
        [bot, seq],
      );
      _database.execute('DELETE FROM messages WHERE bot=? AND seq=?', [
        bot,
        seq,
      ]);
    }
  });
  int level(String id) {
    final counts = _database.select(
      "SELECT (SELECT count(*) FROM messages WHERE sender=1 AND bot=?) AS messages,(SELECT count(*) FROM notes WHERE bot=? AND kind='flow') AS flows",
      [id, id],
    ).single;
    var points =
        (counts['messages'] as int) ~/ 5 + 30 * (counts['flows'] as int);
    var level = 1;
    while (level < 99 && points >= 5 * level) {
      points -= 5 * level;
      level++;
    }
    return level;
  }

  List<Message> history(
    String id, {
    int? before,
    int limit = -1,
    String query = '',
  }) => [
    for (final row in _database.select(
      'SELECT * FROM messages WHERE bot=? '
      "${before == null ? '' : 'AND seq<? '}"
      "${query.isEmpty ? '' : 'AND instr(lower(body),lower(?))>0 '}"
      'ORDER BY seq DESC LIMIT ?',
      [id, ?before, if (query.isNotEmpty) query, limit],
    ).reversed)
      _message(row),
  ];

  Message _message(Row row) => switch (row) {
    {'seq': int seq, 'body': String body, 'sender': int sender}
        when sender == 0 || sender == 1 =>
      (
        id: '$seq',
        sequence: seq,
        text: body,
        isUser: sender == 1,
        at: row['at'] as int?,
        model: row['model'] as String?,
      ),
    _ => throw const FormatException('Invalid message'),
  };

  int get messageCount =>
      _database.select('SELECT COUNT(*) AS n FROM messages').single['n'] as int;
  int get noteCount =>
      _database.select('SELECT COUNT(*) AS n FROM notes').single['n'] as int;
  List<({String bot, int seq, String text})> recentTasks() => [
    for (final row in _database.select(
      'SELECT bot,seq,body FROM messages WHERE task=1 ORDER BY seq DESC LIMIT 40',
    ))
      if (row case {'bot': String id, 'seq': int seq, 'body': String text})
        (bot: id, seq: seq, text: text),
  ];

  List<UsageBucket> usage({bool week = false, DateTime? now}) {
    final current = (now ?? DateTime.now()).toUtc().add(
      const Duration(hours: 8),
    );
    final start =
        DateTime.utc(current.year, current.month, current.day)
            .subtract(Duration(days: week ? 6 : 0, hours: 8))
            .millisecondsSinceEpoch ~/
        1000;
    return [
      for (final row in _database.select(
        '''
        SELECT bot,task,(at-?)/? AS bucket,count(*) AS n FROM messages
        WHERE sender=0 AND at>=? AND at<? GROUP BY bot,task,bucket
      ''',
        [start, week ? 86400 : 14400, start, start + (week ? 7 : 1) * 86400],
      ))
        if (row case {
          'bot': String id,
          'bucket': int bucket,
          'task': final task,
          'n': int n,
        })
          (
            bot: id,
            bucket: bucket,
            task: task == null ? null : task == 1,
            count: n,
          ),
    ];
  }

  void finish(
    String id,
    String input,
    String reply, {
    String nextDraft = '',
    bool task = false,
    int? sentAt,
    String? model,
    Question? resolved,
    QuestionDraft? question,
    bool preserveDraft = false,
  }) {
    _transaction(() {
      if (id == 'chief' && input.trim().isNotEmpty && reply.trim().isNotEmpty) {
        markGuide('hello');
      }
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      _database.execute(
        '''
        INSERT INTO messages(seq,bot,sender,body,at,task,model) VALUES
          ((SELECT max(coalesce(max(seq),0),?)+1 FROM messages),?,1,?,?,NULL,NULL),
          (NULL,?,0,?,?,?,?)
        ''',
        [
          maxMarker(0),
          id,
          input,
          sentAt ?? now,
          id,
          reply,
          now,
          task ? 1 : 0,
          model,
        ],
      );
      if (resolved != null || question != null) {
        _finishQuestion(id, resolved, question);
      }
      if (preserveDraft) return;
      _database.execute('UPDATE bots SET draft=? WHERE id=? AND draft=?', [
        nextDraft,
        id,
        input,
      ]);
    });
  }

  String? label(String pin) => switch (_database.select(
    'SELECT name FROM labels WHERE pin=?',
    [pin],
  ).firstOrNull?['name']) {
    String name => name,
    _ => null,
  };
  void rename(String pin, String name) => _database.execute(
    'INSERT OR REPLACE INTO labels VALUES(?,?)',
    [pin, name],
  );
  String remoteDraft(String identity, String id) => switch (_database.select(
    'SELECT body FROM remote WHERE identity=? AND bot=?',
    [identity, id],
  ).firstOrNull?['body']) {
    String body => body,
    _ => '',
  };
  void editRemote(String identity, String id, String text) => _database.execute(
    "INSERT INTO remote(identity,bot,body) VALUES(?,?,?) ON CONFLICT(identity,bot) DO UPDATE SET body=excluded.body",
    [identity, id, text],
  );
  String operation(String identity, String id, String request, String next) {
    final rows = _database.select(
      'SELECT operation FROM remote WHERE identity=? AND bot=? AND request=?',
      [identity, id, request],
    );
    if (rows.firstOrNull?['operation'] case String previous) return previous;
    _database.execute(
      "INSERT INTO remote VALUES(?,?,'',?,?) ON CONFLICT(identity,bot) DO UPDATE SET operation=excluded.operation,request=excluded.request",
      [identity, id, next, request],
    );
    return next;
  }

  void received(
    String identity,
    String key,
    String operation,
    ({String id, String text})? draft,
  ) => _transaction(() {
    _database.execute(
      'UPDATE remote SET request=NULL,operation=NULL WHERE identity=? AND bot=? AND operation=?',
      [identity, key, operation],
    );
    if (_database.updatedRows == 0) return;
    if (draft != null) {
      _database.execute(
        "UPDATE remote SET body='' WHERE identity=? AND bot=? AND body=?",
        [identity, draft.id, draft.text],
      );
    }
    _database.execute(
      "DELETE FROM remote WHERE identity=? AND bot=? AND body=''",
      [identity, key],
    );
  });
  void clearTailscaleGrant(String pin) {
    final grant = option('tailscale/$pin');
    if (grant == null) return;
    final identity = '$pin/$grant';
    _transaction(() {
      _database.execute('DELETE FROM options WHERE key=?', ['tailscale/$pin']);
      _database.execute('DELETE FROM remote WHERE identity IN (?,?,?)', [
        identity,
        '$identity/queued',
        '$identity/report',
      ]);
      _database.execute('DELETE FROM options WHERE instr(key,?)=1', [
        'read/$identity/',
      ]);
    });
  }

  void clearComputer(String pin) {
    _transaction(() {
      _database.execute(
        'DELETE FROM remote WHERE substr(identity,1,length(?)+1)=?',
        [pin, '$pin/'],
      );
      _database.execute('DELETE FROM options WHERE instr(key,?)=1', [
        'read/$pin/',
      ]);
      _database.execute('DELETE FROM options WHERE key=?', ['tailscale/$pin']);
      _database.execute('DELETE FROM labels WHERE pin=?', [pin]);
    });
  }

  void close() => _database.close();
}

typedef Note = ({int id, String kind, String body, int at});
const noteKinds = {'note', 'flow', 'unfinished'};
