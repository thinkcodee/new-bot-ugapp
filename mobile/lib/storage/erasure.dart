part of 'phone_store.dart';

extension Erasure on PhoneStore {
  // A rollback copy belongs to every Bot. Only remove these on explicit request.
  Iterable<File> _upgradeCopies() sync* {
    if (_path == ':memory:') return;
    final database = File(_path).absolute;
    final suffix = RegExp(r'^\.v[1-6](?:\.\d+)?(?:-journal|-wal|-shm)?$');
    for (final file in database.parent.listSync(followLinks: false)) {
      if (file is File &&
          file.path.startsWith(database.path) &&
          suffix.hasMatch(file.path.substring(database.path.length))) {
        yield file;
      }
    }
  }

  bool get hasUpgradeCopies => _upgradeCopies().isNotEmpty;

  void removeUpgradeCopies() {
    for (final file in _upgradeCopies()) {
      file.deleteSync();
    }
  }

  // Scan only recycle-bin timestamps on resume, never the contents of drafts.
  Iterable<String> expiredBots(DateTime now) sync* {
    const prefix = 'restoreBy/';
    for (final row in _database.select(
      "SELECT key,value FROM options WHERE key GLOB 'restoreBy/*'",
    )) {
      final until = int.tryParse(row['value'] as String);
      if (until != null && until <= now.millisecondsSinceEpoch) {
        yield (row['key'] as String).substring(prefix.length);
      }
    }
  }

  void eraseDismissed(String id, String models) => _transaction(() {
    if (id == 'chief' ||
        int.tryParse(option('restoreBy/$id') ?? '') == null ||
        handoffs.hasPending(id)) {
      throw const FormatException();
    }
    final high = _database
        .select('SELECT max(seq) AS last FROM messages')
        .single['last'];
    if (high is int) setOption('messageHigh', '${maxMarker(high)}');
    for (final field in const [
      'avatar',
      'color',
      'group',
      'image',
      'online',
      'placement',
      'questions',
      'restoreBy',
      'style',
      'summary',
      'tokens',
    ]) {
      _database.execute('DELETE FROM options WHERE key=?', ['$field/$id']);
    }
    if (option('pinOrder') case final order?) {
      final pins = jsonDecode(order) as List<Object?>;
      setOption(
        'pinOrder',
        jsonEncode(pins..removeWhere((item) => item == id)),
      );
    }
    setOption('models', models);
    handoffs._erase(id);
    _database.execute('DELETE FROM messages WHERE bot=?', [id]);
    _database.execute('DELETE FROM notes WHERE bot=?', [id]);
    _database.execute('DELETE FROM bots WHERE id=?', [id]);
  });

  // Persist the user's confirmation before any asynchronous keychain work.
  void requestErase() => setOption('erasePending', '1');
  bool get erasePending => option('erasePending') == '1';

  void finishErase() {
    if (!erasePending) throw StateError('Missing erase request');
    removeUpgradeCopies();
    _transaction(() {
      _database.execute('''
        DELETE FROM handoffs;
        DELETE FROM remote;
        DELETE FROM labels;
        DELETE FROM notes;
        DELETE FROM sqlite_sequence WHERE name='notes';
        DELETE FROM messages;
        DELETE FROM bots;
        DELETE FROM options;
        UPDATE preferences SET language=NULL;
        $_initialBots
      ''');
      setOption('welcome', 'new');
    });
  }
}
