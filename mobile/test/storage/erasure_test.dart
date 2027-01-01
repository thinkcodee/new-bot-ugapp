import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/runtime/accounts.dart';
import 'package:new_bot_mobile/runtime/online.dart';
import 'package:new_bot_mobile/runtime/phone_platform.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late String path;
  late PhoneStore store;
  const target = (pin: 'pin', grant: 'grant', bot: 'shared', label: 'Work');
  setUp(() {
    folder = Directory.systemTemp.createTempSync('erasure-');
    path = '${folder.path}/phone.db';
    store = PhoneStore.open(path);
  });
  tearDown(() {
    store.close();
    folder.deleteSync(recursive: true);
  });

  test('Only a dismissed Bot without outstanding work can be erased', () {
    final local = PhoneRuntime(store);
    addTearDown(local.dispose);
    local.saveBot(
      'work',
      'Work',
      'translate',
      'personal memory',
      model: (choice: const Choice.unset()),
    );
    local.edit('work', 'saved draft');
    store.finish('work', 'private prompt', 'completed');
    final last = store.history('work').last.sequence;
    store.keep('work', 'private note');
    store.keep('chief', 'keep');
    store.setOptions({
      'image/work': 'image',
      'avatar/work': 'photo',
      'summary/work': 'text',
      'pinOrder': '["work","chief"]',
    });
    expect(local.deleteBot('chief'), false);
    expect(local.deleteBot('work'), false);
    expect(local.dismiss('work'), true);
    store.handoffs.insert(
      'op',
      'work',
      target,
      'text',
      anchor: last,
      selected: {'message': 'text'},
    );
    expect(local.deleteBot('work'), false);
    store.handoffs.save('op', (
      id: 'task',
      title: 'T',
      status: 'done',
      stopping: false,
      step: 1,
      result: 'R',
    ));
    expect(local.deleteBot('work'), true);
    expect(local.deleteBot('work'), false);
    expect(store.history('work'), isEmpty);
    expect(store.bots.map((b) => b.id), ['chief', 'secretary']);
    expect(store.notes('work'), isEmpty);
    expect(store.notes('chief').single.body, 'keep');
    expect(store.handoffs.recent(), isEmpty);
    expect(local.phone.thread(const Bot('work', '')).draft, isEmpty);
    expect(local.models.choice('work'), isNull);
    expect(local.organization.order, ['chief']);
    for (final name in [
      'summary/work',
      'restoreBy/work',
      'avatar/work',
      'image/work',
      'updated/op',
      'linked/op',
      'excerpts/op',
      'tracked/task/op',
    ]) {
      expect(store.option(name), isNull, reason: name);
    }
    store.finish('chief', 'hello', 'hi');
    expect(store.history('chief').first.sequence, greaterThan(last));
  });

  test('Startup purges expired rows but preserves a restorable Bot', () {
    store.saveBot(id: 'old', name: 'Expired', duty: '', memory: '');
    store.finish('old', 'prompt', 'answer');
    store.setOption('restoreBy/old', '1');
    store.setOption(
      'restoreBy/secretary',
      '${DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch}',
    );
    final local = PhoneRuntime(store);
    addTearDown(local.dispose);
    expect(store.history('old'), isEmpty);
    expect(store.bots.map((b) => b.id), ['chief', 'secretary']);
    expect(local.recoverable.single.bot.id, 'secretary');
    local.restore('secretary');
    expect(local.bots.length, 2);
  });

  test('Backup cleanup only touches migration copies of this database', () {
    for (final suffix in [
      '.v6',
      '.v2.123',
      '.v7',
      '.v6.copy',
      '.v6.1.txt',
      '-copy.v1',
    ]) {
      File('$path$suffix').writeAsStringSync('copy');
    }
    final link = Link('$path.v1')..createSync('$path.v7');
    expect(store.hasUpgradeCopies, isTrue);
    store.removeUpgradeCopies();
    expect(store.hasUpgradeCopies, isFalse);
    expect(File('$path.v6').existsSync(), isFalse);
    expect(File('$path.v2.123').existsSync(), isFalse);
    expect(link.existsSync(), isTrue);
    for (final suffix in ['.v7', '.v6.copy', '.v6.1.txt', '-copy.v1']) {
      expect(File('$path$suffix').existsSync(), isTrue);
    }
    expect(store.bots, isNotEmpty);
  });

  test('Reset resumes after a platform failure and clears all local stores before reopening', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    FlutterSecureStorage.setMockInitialValues({
      'provider.old': 'test',
      'account.id': 'test',
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel('newbot/phone'),
      (call) async => path,
    );
    final calls = <String>[];
    bool locked = true;
    for (final name in [
      'pairing',
      'pairing1',
      'pairing2',
      'pairing3',
      'alerts',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel('newbot/$name'), (
        call,
      ) async {
        if (name == 'pairing1' && locked) {
          throw PlatformException(code: 'locked');
        }
        calls.add('$name.${call.method}');
        return null;
      });
    }
    store.language = 'zh';
    store.finish('chief', 'old', 'text');
    store.draft('secretary', 'input');
    store.keep('secretary', 'note');
    store.handoffs.insert('op', 'chief', target, 'task');
    store.editRemote('pin/grant', 'remote', 'draft');
    store.rename('pin', 'Computer');
    store.setOption('models', 'old choices');
    final copy = File('$path.v6')..writeAsStringSync('old');
    store.requestErase();
    await expectLater(PhonePlatform.open(), throwsA(isA<EraseFailed>()));
    expect(store.erasePending, isTrue);
    locked = false;
    calls.clear();
    final fresh = await PhonePlatform.open();
    addTearDown(fresh.close);
    expect(
      calls,
      unorderedEquals([
        'pairing.remove',
        'pairing1.remove',
        'pairing2.remove',
        'pairing3.remove',
        'alerts.clear',
      ]),
    );
    expect(await Online.vault.readAll(), isEmpty);
    expect(fresh.erasePending, isFalse);
    expect(copy.existsSync(), isFalse);
    expect(fresh.bots.length, 2);
    expect(fresh.bots.last.draft, isEmpty);
    expect(fresh.option('models'), isNull);
    expect(fresh.language, isNull);
    expect(fresh.messageCount, 0);
    expect(fresh.noteCount, 0);
    expect(fresh.handoffs.recent(), isEmpty);
    expect(fresh.label('pin'), isNull);
    expect(fresh.remoteDraft('pin/grant', 'remote'), isEmpty);
  });
}
