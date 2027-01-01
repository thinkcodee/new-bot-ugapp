import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/chat/materials.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

import 'test_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PhoneStore store;
  late PhoneRuntime runtime;
  late StreamController<String> stream;
  late TestClient client;
  List<String> getPrompts() =>
      client.requests.map((request) => request.body).toList();
  setUp(() {
    store = PhoneStore.open(':memory:');
    stream = StreamController<String>();
    runtime = PhoneRuntime(store);
    runtime.edit('chief', 'A');
  });
  tearDown(() async {
    runtime.dispose();
    unawaited(stream.close());
    store.close();
  });
  test(
    'A missing provider blocks both chat and a short task and keeps the draft',
    () async {
      await runtime.send('chief');
      await runtime.send('chief', task: true);
      expect(runtime.failure, LocalFailure.noModel);
      expect(store.history('chief'), isEmpty);
      expect(store.bots.first.draft, 'A');
    },
  );
  test('Starting a short task clears the composer before the reply and only commits a complete turn', () async {
    client = await connectService(runtime, stream: () => stream.stream);
    runtime.edit('secretary', 'private');
    store.saveBot(id: 'chief', name: 'First', duty: 'organize', memory: 'blue');
    final turn = runtime.send('chief', task: true);
    expect(runtime.phone.thread(Bot.chief).draft, isEmpty);
    expect(runtime.phone.thread(Bot.secretary).draft, 'private');
    expect(store.bots.first.draft, 'A');
    stream.add('one');
    await Future<void>.delayed(Duration.zero);
    expect(runtime.partial, 'one');
    expect(store.history('chief'), isEmpty);
    runtime.edit('chief', 'next');
    stream.add(' two');
    unawaited(stream.close());
    await turn;
    expect(getPrompts().single, contains('blue'));
    expect(getPrompts().single, contains('organize'));
    expect(getPrompts().single, isNot(contains('private')));
    final messages = store.history('chief');
    expect(messages.last.text, 'one two');
    expect(messages.first.model, isNull);
    expect(messages.last.model, 'test-model');
    expect(messages.first.at, lessThanOrEqualTo(messages.last.at!));
    await runtime.models.disconnect(runtime.models.accounts.single);
    expect(store.history('chief').last.model, 'test-model');
    expect(store.bots.first.draft, 'next');
  });
  test('Re-entering the same text during generation keeps it as the next draft after restart', () async {
    client = await connectService(runtime, stream: () => stream.stream);
    final turn = runtime.send('chief');
    runtime.edit('chief', 'A');
    stream.add('Answer');
    unawaited(stream.close());
    await turn;
    expect(runtime.phone.thread(Bot.chief).draft, 'A');
    runtime.dispose();
    runtime = PhoneRuntime(store);
    expect(runtime.phone.thread(Bot.chief).draft, 'A');
    expect(store.history('chief'), hasLength(2));
  });
  test('Adding material during generation starts a fresh draft and stopping preserves both texts', () async {
    client = await connectService(runtime, stream: () => stream.stream);
    final turn = runtime.send('chief');
    appendDraft(runtime, 'chief', 'New material');
    runtime.stop();
    await turn;
    expect(runtime.phone.thread(Bot.chief).draft, 'New material');
    expect(store.bots.first.draft, 'New material');
    expect(store.notes('chief').single.body, 'A');
    expect(runtime.savedInputAsNote, isTrue);
    expect(runtime.sending, isEmpty);
  });
  test('Stopping with an empty composer restores the original draft without an extra note', () async {
    client = await connectService(runtime, stream: () => stream.stream);
    final turn = runtime.send('chief');
    runtime.edit('chief', 'temporary');
    runtime.edit('chief', '');
    runtime.stop();
    await turn;
    expect(runtime.phone.thread(Bot.chief).draft, 'A');
    expect(store.bots.first.draft, 'A');
    expect(runtime.savedInputAsNote, isFalse);
    expect(runtime.sending, isEmpty);
    expect(store.notes('chief'), isEmpty);
  });
  test(
    'Revocation cancels generation and suppresses stale output and retries',
    () async {
      client = await connectService(runtime, stream: () => stream.stream);
      final turn = runtime.send('chief');
      await Future<void>.delayed(Duration.zero);
      await runtime.models.disconnect(runtime.models.accounts.single);
      stream.add('late');
      await turn;
      await runtime.send('chief');
      expect(stream.hasListener, isFalse);
      expect(getPrompts(), hasLength(1));
      expect(store.history('chief'), isEmpty);
      expect(store.bots.first.draft, 'A');
      expect(runtime.ready('chief'), isFalse);
    },
  );
  test(
    'Long past replies cannot permanently block the next local message',
    () async {
      client = await connectService(runtime, reply: 'answer');
      store.finish('chief', 'very old', 'z' * 12000);
      store.finish('chief', 'recent', 'received');
      runtime.dispose();
      runtime = PhoneRuntime(store);
      await runtime.send('chief');
      expect(getPrompts().single, isNot(contains('very old')));
      expect(getPrompts().single, contains('received'));
      expect(store.history('chief'), hasLength(6));
      runtime.edit('chief', 'z' * 12001);
      await runtime.send('chief');
      expect(runtime.failure, LocalFailure.tooLong);
      expect(getPrompts(), hasLength(1));
      expect(store.bots.first.draft, hasLength(12001));
    },
  );
  test(
    'An unavailable provider never retries with another recipient',
    () async {
      client = await connectService(runtime, stream: () => stream.stream);
      final turn = runtime.send('chief');
      stream.addError(Exception());
      await turn;
      expect(getPrompts(), hasLength(1));
      expect(runtime.failure, isNotNull);
      expect(runtime.phone.thread(Bot.chief).draft, 'A');
      expect(store.notes('chief'), isEmpty);
      expect(store.bots.first.draft, 'A');
    },
  );
}
