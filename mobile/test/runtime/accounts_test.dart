import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/runtime/accounts.dart';
import 'package:new_bot_mobile/runtime/online.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/settings/services.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

class _LockedKeys extends MapView<String, String> {
  _LockedKeys() : super({});
  bool locked = true;

  @override
  String? remove(Object? key) {
    if (locked) throw PlatformException(code: 'locked');
    return super.remove(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PhoneStore store;
  late PhoneRuntime local;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    store = PhoneStore.open(':memory:');
    local = PhoneRuntime(store);
  });
  tearDown(() {
    local.dispose();
    store.close();
  });
  test('Preset addresses match the desktop catalog', () {
    final source = File('../shared/modelServices.ts').readAsStringSync();
    for (final service in Service.values.where((s) => s != Service.custom)) {
      expect(source, contains("id: '${service.name}',"));
      expect(source, contains("baseURL: '${service.base}',"));
    }
    expect(Service.values.length, 13);
  });
  test('A main choice never replaces an paused or v9 direct choice', () async {
    store.setOption(
      'online/secretary',
      'old · https://old.test/chat/completions',
    );
    const secret = 'unique-credential-1234';
    await local.models.add(
      Service.openai,
      'OpenAI',
      'https://api.openai.com/v1',
      Api.responses,
      secret,
      ['first', 'second'],
      'first',
      main: true,
    );
    final account = local.models.accounts.single;
    expect(
      local.recipient('chief'),
      'first · https://api.openai.com/v1/responses',
    );
    expect(local.recipient('secretary'), startsWith('old · '));
    expect(store.option('models'), isNot(contains(secret)));
    local.models.select('chief', const Choice.unset());
    expect(local.recipient('chief'), isNull);
    expect(local.ready('chief'), false);
    local.models.select('chief', Choice(account.id, 'second'));
    final restored = ModelBook(store, () {});
    expect(restored.choice('chief')?.model, 'second');
    expect((await restored.provider('chief')).model, 'second');
    expect(await Online.vault.read(key: account.slot), isNotNull);
    await local.models.disconnect(account);
    expect(local.recipient('chief'), isNull);
    expect(local.recipient('secretary'), startsWith('old · '));
    expect(await Online.vault.read(key: account.slot), isNull);
  });
  test('A saved device-only choice never inherits a cloud account on upgrade or restart', () async {
    store.setOption(
      'models',
      '{"accounts":[],"selections":{"chief":["",""]},"search":false}',
    );
    await local.models.add(
      Service.custom,
      'Test',
      'https://example.test',
      Api.chat,
      'example-credential',
      ['first'],
      'first',
      main: true,
    );
    final restored = PhoneRuntime(store);
    addTearDown(restored.dispose);
    expect(restored.ready('secretary'), isTrue);
    expect(restored.ready('chief'), isFalse);
    restored.edit('chief', 'private');
    await restored.send('chief');
    expect(restored.failure, LocalFailure.noModel);
    expect(store.bots.first.draft, 'private');
    expect(store.history('chief'), isEmpty);
    restored.models.select('chief', null);
    expect(restored.ready('chief'), isTrue);
    expect(restored.failure, isNull);
    expect(store.bots.first.draft, 'private');
  });

  test(
    'Revoking one account does not route its bots to another cloud',
    () async {
      for (final model in ['a', 'b']) {
        await local.models.add(
          Service.custom,
          model,
          'https://example.org/$model',
          Api.chat,
          'k-$model',
          [model],
          model,
          main: model == 'b',
        );
      }
      final first = local.models.accounts.first;
      local.models.select('chief', Choice(first.id, 'a'));
      await local.models.disconnect(first);
      expect(local.recipient('chief'), isNull);
      expect(local.recipient('secretary'), startsWith('b · '));
    },
  );
  test(
    'Rotating a key migrates selections and drops the previous secure slot',
    () async {
      final book = local.models;
      await book.add(
        Service.deepseek,
        'DeepSeek',
        Service.deepseek.base,
        Api.chat,
        'demo-account-one',
        ['first', 'next'],
        'first',
        main: true,
      );
      final previous = book.accounts.single;
      expect(book.search, isFalse);
      book.setSearch(true);
      local.saveBot(
        null,
        'A',
        '',
        '',
        model: (choice: Choice(previous.id, 'next')),
      );
      final bot = local.bots.last.id;
      await book.add(
        Service.deepseek,
        'DeepSeek',
        Service.deepseek.base,
        Api.chat,
        'demo-account-two',
        ['first', 'next'],
        'first',
        main: false,
        replacing: previous,
      );
      final current = book.accounts.single;
      expect(await Online.vault.read(key: previous.slot), isNull);
      expect((await book.provider(bot)).model, 'next');
      expect(book.choice(bot)?.account, current.id);
      expect(book.main.account, current.id);
      expect(book.search, isTrue);
      expect(store.option('models'), isNot(contains('demo-account-')));
      await book.disconnect(current);
      expect(book.search, isFalse);
      expect(() => book.setSearch(true), throwsFormatException);
      expect(local.recipient(bot), isNull);
    },
  );
  test('A stale selection cannot partially save a new bot', () {
    expect(
      () => local.saveBot(
        null,
        'Orphan',
        '',
        '',
        model: (choice: const Choice('gone', 'id')),
      ),
      throwsFormatException,
    );
    expect(local.bots, hasLength(2));
  });

  testWidgets(
    'Key removal failures keep the saved account and allow retry after a restart without clearing active keys',
    (tester) async {
      final vault = _LockedKeys();
      FlutterSecureStorage.setMockInitialValues(vault);
      final book = local.models;
      Future<void> add(String model, {Account? replacing}) => book.add(
        Service.custom,
        model,
        'https://example.test/$model',
        Api.chat,
        'test-credential-$model',
        [model],
        model,
        main: true,
        replacing: replacing,
      );
      await add('first');
      final previous = book.accounts.single;
      await add('second', replacing: previous);
      final current = book.accounts.single;
      expect((await book.provider('chief')).model, 'second');
      await add('third');
      await book.disconnect(current);
      expect(vault, hasLength(3));
      expect(store.option('models'), isNot(contains('test-credential')));
      final restored = PhoneRuntime(store);
      addTearDown(restored.dispose);
      await tester.pumpWidget(
        PhoneScope(
          runtime: restored,
          child: const NewBot(home: Models([])),
        ),
      );
      await tester.pumpAndSettle();
      final retry = find.text('Retry key removal');
      expect(retry, findsOneWidget);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Your model settings are saved'),
        findsWidgets,
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(retry, findsOneWidget);
      vault.locked = false;
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(retry, findsNothing);
      expect(vault.keys, [restored.models.accounts.single.slot]);
      expect((await restored.models.provider('chief')).model, 'third');
    },
  );
  test('Disconnecting a legacy account stops delivery even if its key is still locked', () async {
    final vault = _LockedKeys()..['provider.chief'] = 'old';
    FlutterSecureStorage.setMockInitialValues(vault);
    store.setOption(
      'online/chief',
      'old · https://example.test/chat/completions',
    );
    await local.models.removeLegacy('chief');
    expect(local.ready('chief'), isFalse);
    expect(local.models.legacy('chief'), isNull);
    expect(vault.keys, ['provider.chief']);
  });
  test('Stale cleanup entries never remove active or unrelated keys', () async {
    final book = local.models;
    await book.add(
      Service.custom,
      'Test',
      'https://example.test',
      Api.chat,
      'example-credential',
      ['first'],
      'first',
      main: true,
    );
    final active = book.accounts.single.slot;
    store.setOption(
      'online/secretary',
      'old · https://example.test/chat/completions',
    );
    for (final key in ['provider.secretary', 'paired', 'account.unused']) {
      await Online.vault.write(key: key, value: 'test');
    }
    store.setOption(
      'retiredKeys',
      jsonEncode([active, 'provider.secretary', 'paired', 'account.unused']),
    );
    await book.retryKeyRemoval();
    for (final key in [active, 'provider.secretary', 'paired']) {
      expect(await Online.vault.read(key: key), isNotNull);
    }
    expect(await Online.vault.read(key: 'account.unused'), isNull);
    expect(book.hasRetiredKeys, isFalse);
  });
  test(
    'A new main account does not capture a previously disconnected v9 bot',
    () async {
      const address = 'https://example.test/v1/chat/completions';
      store.setOption('online/chief', 'v9 · $address');
      await Online.vault.write(
        key: 'provider.chief',
        value: jsonEncode([address, 'v9', 'old-demo']),
      );
      expect((await local.models.provider('chief')).model, 'v9');
      await local.models.removeLegacy('chief');
      await local.models.add(
        Service.custom,
        'New',
        'https://new.test',
        Api.chat,
        'demo-12345',
        ['m'],
        'm',
        main: true,
      );
      expect(await Online.vault.read(key: 'provider.chief'), isNull);
      expect(local.recipient('chief'), isNull);
      expect(local.recipient('secretary'), startsWith('m · '));
    },
  );
  test('Reject unsafe addresses and accept a full endpoint or a base', () {
    for (final base in [
      'http://test.com',
      'https://a@b',
      'https://a.test/?key=abc',
      'https://a.test#test',
      'https://a.test/ bad',
    ]) {
      expect(() => endpoint(base, Api.messages), throwsFormatException);
    }
    expect(
      endpoint('https://a.test/v1/', Api.chat),
      'https://a.test/v1/chat/completions',
    );
    expect(
      endpoint('https://a.test/v1/responses', Api.responses),
      'https://a.test/v1/responses',
    );
  });
  Stream<List<int>> lines(List<String> data) =>
      Stream.value(utf8.encode(data.map((e) => 'data: $e\n\n').join()));
  test('Responses use input images and terminate only on completed', () async {
    final online = Online(
      'https://a.test/responses',
      'model',
      'secret',
      Api.responses,
    );
    final body = online.payload('question', 'data:image/png;base64,AA==');
    expect(body['store'], false);
    expect(jsonEncode(body), contains('input_image'));
    const delta = '{"type":"response.output_text.delta","delta":"Part"}';
    final usage = <int>[];
    expect(
      await Online.decode(
        lines([
          delta,
          '{"type":"response.completed","response":{"usage":{"total_tokens":7}}}',
        ]),
        usage.add,
        Api.responses,
      ).last,
      'Part',
    );
    expect(usage, [7]);
    await expectLater(
      Online.decode(lines([delta]), null, Api.responses).drain<void>(),
      throwsFormatException,
    );
  });
  test('Messages converts images and counts input plus final output', () async {
    final online = Online(
      'https://a.test/messages',
      'model',
      'secret',
      Api.messages,
    );
    expect(
      jsonEncode(online.payload('text', 'data:image/png;base64,AA==')),
      contains('"media_type":"image/png"'),
    );
    final usage = <int>[];
    expect(
      await Online.decode(
        lines([
          '{"type":"message_start","message":{"usage":{"input_tokens":4}}}',
          '{"type":"content_block_delta","delta":{"type":"text_delta","text":"hello"}}',
          '{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":2}}',
          '{"type":"message_stop"}',
        ]),
        usage.add,
        Api.messages,
      ).last,
      'hello',
    );
    expect(usage, [6]);
  });
}
