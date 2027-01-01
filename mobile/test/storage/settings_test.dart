import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';
import 'package:sqlite3/sqlite3.dart';

import '../runtime/test_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Upgrade preserves a v5 database, backs it up and distinguishes new tasks from old replies', () {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/phone.db';
    final old = PhoneStore.open(path);
    old.language = 'zh';
    old.keep('chief', 'document');
    old.finish('chief', 'hi', 'old');
    old.draft('chief', 'draft');
    old.setOption('online/chief', 'model');
    old.close();
    final db = sqlite3.open(path);
    db.execute("DELETE FROM options WHERE key='welcome'");
    db.execute(
      'ALTER TABLE preferences ADD COLUMN allowed INTEGER NOT NULL DEFAULT 2; ALTER TABLE messages DROP COLUMN model; DROP INDEX completed_usage; DROP INDEX recent_tasks; ALTER TABLE messages DROP COLUMN task; PRAGMA user_version=5',
    );
    db.close();
    final store = PhoneStore.open(path);
    addTearDown(store.close);
    expect(File('$path.v5').existsSync(), isTrue);
    expect(store.option('welcome'), isNull);
    expect(store.language, 'zh');
    expect(store.option('online/chief'), 'model');
    expect(store.bots.first.draft, 'draft');
    expect(store.notes('chief').single.body, 'document');
    expect(store.history('chief').last.text, 'old');
    store.finish('chief', 'draft', 'chat');
    store.finish('secretary', 'summarize', 'done', task: true);
    final usage = store.usage();
    expect(usage.length, 3);
    expect(
      usage.map((entry) => entry.task),
      unorderedEquals([null, false, true]),
    );
    expect(store.recentTasks().single.text, 'done');
    store.removeMessages('secretary', {store.recentTasks().single.seq});
    expect(store.recentTasks(), isEmpty);
    expect(store.usage().length, 2);
  });
  test('Only inactive non-main bots can move to trash and restore with drafts and history', () async {
    final store = PhoneStore.open(':memory:');
    addTearDown(store.close);
    final local = PhoneRuntime(store);
    addTearDown(local.dispose);
    local.saveBot('editor', 'Editor', 'duty', 'remember');
    await connectService(local, reply: 'Summary');
    local.edit('editor', 'task');
    final running = local.send('editor', task: true);
    expect(local.dismiss('editor'), isFalse);
    await running;
    local.edit('editor', 'draft');
    expect(local.dismiss('chief'), isFalse);
    expect(local.dismiss('editor'), isTrue);
    expect(local.bots.map((b) => b.id), isNot(contains('editor')));
    expect(local.recoverable.single.bot.id, 'editor');
    await local.send('editor');
    expect(store.history('editor').length, 2);
    local.restore('editor');
    expect(local.recoverable, isEmpty);
    expect(local.bots.last.id, 'editor');
    expect(store.bots.last.draft, 'draft');
    expect(store.bots.last.memory, 'remember');
  });
}
