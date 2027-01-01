import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/devices/bot_list.dart';
import 'package:new_bot_mobile/runtime/online.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';

import 'test_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Version four profiles require history scope and a valid bot', () {
    final frame = {
      'kind': 'session',
      'protocol': 4,
      'seq': 0,
      'grant': '63681b01-3266-4b0a-938d-5dec0cc7fb20',
      'recipient': 'example.org',
      'permissions': [
        'read',
        'history',
        'reports',
        'core',
        'routines',
        'materials',
        'web',
        'team',
        'amend',
      ],
      'bots': [
        {'id': 'chief', 'name': 'CEO'},
      ],
      'threads': [
        {
          'id': 'chief',
          'messages': <Object>[],
          'questions': <Object>[],
          'tasks': <Object>[],
          'reply': null,
          'profile': {'shape': 'blob', 'color': '#012345', 'level': 7},
        },
      ],
    };
    expect((parseFrame(frame) as Snapshot).profiles['chief']?.level, 7);
    expect(
      () => parseFrame({
        ...frame,
        'permissions': ['read'],
      }),
      throwsFormatException,
    );
    expect(() => parseFrame({...frame, 'protocol': 3}), throwsFormatException);
  });
  test('SSE accumulates complete UTF-8, records usage, rejects a truncated stream and refuses http', () async {
    const text =
        'data: {"choices":[{"delta":{"content":"开"}}]}\n\ndata: {"choices":[{"delta":{"content":"始"}}]}\ndata: {"usage":{"total_tokens":24}}\ndata: [DONE]\n';
    int? tokens;
    final stream = Online.decode(
      Stream.fromIterable(utf8.encode(text).map((byte) => [byte])),
      (count) => tokens = count,
    );
    expect(await stream.toList(), ['开', '开始']);
    expect(tokens, 24);
    await expectLater(
      Online.decode(
        Stream.value(utf8.encode(text.split('data: [DONE]').first)),
        null,
      ).last,
      throwsFormatException,
    );
    await expectLater(
      Online('http://example.org', 'model', 'key').reply('test').last,
      throwsFormatException,
    );
  });
  test('An interrupted response is recoverable and never becomes a completed message', () async {
    final store = PhoneStore.open(':memory:');
    final stream = StreamController<String>();
    final local = PhoneRuntime(store);
    addTearDown(store.close);
    addTearDown(local.dispose);
    await connectService(local, stream: () => stream.stream);
    local.edit('chief', 'first');
    final run = local.send('chief');
    stream.add('draft result');
    await Future<void>.delayed(Duration.zero);
    local.edit('chief', 'second');
    local.stop();
    await run;
    expect(
      store.notes('chief', kind: 'unfinished').single.body,
      'draft result',
    );
    expect(store.notes('chief', kind: 'note').single.body, 'first');
    expect(store.bots.first.draft, 'second');
    expect(store.history('chief'), isEmpty);
    await stream.close();
  });
  testWidgets(
    'The phone list and drawer can find and reuse notes and flows without any model',
    (tester) async {
      final store = PhoneStore.open(':memory:');
      addTearDown(store.close);
      store.keep('chief', 'Customer one');
      store.keep('chief', 'Customer two');
      store.keep('chief', 'Customer three');
      store.keep('chief', 'Review\nKeep deadlines', kind: 'flow');
      final local = PhoneRuntime(store);
      addTearDown(local.dispose);
      await tester.pumpWidget(
        PhoneScope(
          runtime: local,
          child: const NewBot(home: BotList()),
        ),
      );
      Future<void> tap(Finder target) async {
        await tester.tap(target.first);
        await tester.pumpAndSettle();
      }

      await tap(find.bySemanticsLabel('Search bots, messages and files'));
      await tester.enterText(find.byType(EditableText), 'two');
      await tester.pumpAndSettle();
      expect(find.text('Customer two'), findsOneWidget);
      expect(find.text('Customer three'), findsNothing);
      await tap(find.bySemanticsLabel('Search bots, messages and files'));
      await tap(find.text('Main bot'));
      await tap(find.bySemanticsLabel('Bot panel'));
      await tap(find.text('Library'));
      await tap(find.text('Customer two'));
      await tap(find.text('Add to draft'));
      expect(store.bots.first.draft, 'Customer two');
      await tap(find.text('Bot core'));
      await tester.drag(find.text('Memory'), const Offset(0, -300));
      await tester.pumpAndSettle();
      await tap(find.textContaining('Keep deadlines'));
      await tap(find.text('Apply flow'));
      expect(store.bots.first.draft, contains('Keep deadlines'));
      expect(store.bots.first.draft, contains('Customer two'));
      expect(store.history('chief'), isEmpty);
    },
  );
}
