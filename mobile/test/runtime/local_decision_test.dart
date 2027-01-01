import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/chat/chrome.dart';
import 'package:new_bot_mobile/devices/bot_list.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/runtime/ask_user.dart';
import 'package:new_bot_mobile/runtime/online.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

import 'test_service.dart';

const lunch = '请调用 ask_user 工具让我选择今天的午餐，问题是「中午吃什么？」，选项是火锅、烤肉、日料。等我选择。';
const question = '中午吃什么？';
const choices = ['火锅', '烤肉', '日料'];

TestResponse ask({
  String name = 'ask_user',
  String title = question,
  List<String> answers = choices,
  bool complete = true,
}) {
  final arguments = jsonEncode({'question': title, 'answers': answers});
  final events = [
    for (final function in [
      {'name': name, 'arguments': arguments.substring(0, 14)},
      {'arguments': arguments.substring(14)},
    ])
      {
        'choices': [
          {
            'index': 0,
            'delta': {
              'content': null,
              'tool_calls': [
                {'index': 0, 'type': 'function', 'function': function},
              ],
            },
          },
        ],
      },
    {
      'choices': [
        {'delta': <String, Object>{}, 'finish_reason': 'tool_calls'},
      ],
    },
    {
      'choices': <Object>[],
      'usage': {'total_tokens': 65},
    },
  ];
  return TestResponse.stream(() async* {
    for (final item in events) {
      yield 'data: ${jsonEncode(item)}\n\n';
    }
    if (complete) yield 'data: [DONE]\n\n';
  });
}

TestResponse result(String text) => TestResponse.stream(() async* {
  final event = jsonEncode({
    'choices': [
      {
        'delta': {'content': text},
        'finish_reason': 'stop',
      },
    ],
  });
  yield 'data: $event\n\n';
  yield 'data: [DONE]\n\n';
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PhoneStore store;
  late PhoneRuntime local;
  const bot = 'secretary';
  setUp(() {
    store = PhoneStore.open(':memory:');
    addTearDown(store.close);
    local = PhoneRuntime(store);
    addTearDown(local.dispose);
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      PhoneScope(
        runtime: local,
        child: const NewBot(language: 'zh', home: BotList()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('秘书 Bot').first);
    await tester.pumpAndSettle();
  }

  Finder title(String text) =>
      find.descendant(of: find.byType(ChatHeader), matching: find.text(text));

  test('A tool call without text is a completed turn and stays with the original bot', () async {
    final client = await connectService(local);
    client.response = ask();
    local.edit(bot, lunch);
    await local.send(bot);
    expect(local.failure, isNull);
    expect(store.questions(bot), hasLength(1));
    expect(store.history(bot).last.text, question);
  });
  testWidgets(
    'A tool-only lunch reply in This phone opens the island and answers without sending the composer draft',
    (tester) async {
      final client = await connectService(local);
      client.response = ask();
      await open(tester);
      final field = find.byType(EditableText);
      await tester.enterText(field, lunch);
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('发送'));
      await tester.pump();
      await tester.pumpAndSettle();
      final Object? payload = jsonDecode(client.requests.single.body);
      expect(
        payload,
        containsPair('tools', [
          containsPair('function', containsPair('name', 'ask_user')),
        ]),
      );
      expect(local.active, isNull);
      expect(local.failure, isNull);
      expect(store.questions(bot), hasLength(1));
      expect(title(question), findsOneWidget);
      expect(tester.widget<Text>(title(question)).maxLines, 1);
      expect(store.option('tokens/$bot'), '65');
      await tester.enterText(field, '保留下一条草稿');
      await tester.pump();
      await tester.tap(title(question));
      await tester.pumpAndSettle();
      for (final label in choices) {
        expect(find.text(label), findsOneWidget);
      }
      client.response = result('选好了。');
      await tester.tap(find.text('火锅'));
      await tester.pumpAndSettle();
      expect(client.requests, hasLength(2));
      final followUp = client.requests.last.body;
      expect(followUp, contains('replyTo'));
      expect(followUp, isNot(contains('保留下一条草稿')));
      expect(store.history(bot).map((m) => m.text), [
        lunch,
        contains(question),
        '火锅',
        '选好了。',
      ]);
      expect(title(question), findsNothing);
      expect(find.text('保留下一条草稿'), findsOneWidget);
      expect(store.history('chief'), isEmpty);
    },
  );

  Future<TestClient> waiting() async {
    final client = await connectService(local);
    client.response = ask();
    local.edit(bot, lunch);
    await local.send(bot);
    return client;
  }

  test('A plain list stays text and short tasks do not offer tools', () async {
    final client = await connectService(local);
    client.response = result('$question\n火锅、烤肉、日料');
    local.edit(bot, lunch);
    await local.send(bot);
    expect(store.questions(bot), isEmpty);
    local.edit(bot, '列出要点');
    await local.send(bot, task: true);
    expect(client.requests.last.body, isNot(contains('"tools"')));
    expect(store.questions(bot), isEmpty);
    expect(store.history(bot), hasLength(4));
  });
  test(
    'Editing a separate photo draft does not attach it to an answer',
    () async {
      final client = await waiting();
      final pending = store.questions(bot).single;
      local.edit(bot, '另外一条');
      store.setOption('image/$bot', 'data:image/png;base64,AA==');
      client.response = result('好');
      await local.send(bot, answer: (question: pending, text: '换个地方吃'));
      expect(store.questions(bot), isEmpty);
      expect(store.bots.last.draft, '另外一条');
      expect(store.option('image/$bot'), isNotEmpty);
      expect(client.requests.last.body, isNot(contains('image_url')));
      await local.send(bot, answer: (question: pending, text: '烤肉'));
      expect(client.requests, hasLength(2));
    },
  );
  test(
    'An interrupted or invalid call never commits a question or loses input',
    () async {
      final client = await connectService(local);
      for (final response in [
        ask(complete: false),
        ask(answers: ['咖啡', '咖啡 ']),
        ask(answers: ['ok']),
        ask(answers: ['\n', 'hello']),
        ask(title: 'a' * 121),
        ask(name: 'not_ask_user'),
      ]) {
        client.response = response;
        local.edit(bot, lunch);
        await local.send(bot);
        expect(local.failure, LocalFailure.cloud);
        expect(store.history(bot), isEmpty);
        expect(store.questions(bot), isEmpty);
        expect(store.bots.last.draft, lunch);
      }
    },
  );

  test('A question survives relaunch and restoration, but cannot return after deletion', () async {
    final client = await waiting();
    final item = store.questions(bot).single;
    final restarted = PhoneRuntime(store);
    addTearDown(restarted.dispose);
    expect(restarted.phone.decisions, 1);
    expect(
      restarted.phone.thread(Bot.secretary).questions.single.matches(item),
      isTrue,
    );
    expect(restarted.dismiss(bot), isTrue);
    expect(restarted.phone.decisions, 0);
    restarted.restore(bot);
    expect(restarted.phone.decisions, 1);
    restarted.ignoreQuestion(Bot.secretary, item, restore: false);
    expect(restarted.phone.decisions, 0);
    store.removeMessages(bot, {item.seq});
    restarted.refresh(bot, removed: {item.seq});
    expect(
      () => restarted.ignoreQuestion(Bot.secretary, item, restore: true),
      throwsFormatException,
    );
    expect(store.questions(bot), isEmpty);
    client.response = ask();
    restarted.edit(bot, lunch);
    await restarted.send(bot);
    final second = store.questions(bot).single;
    expect(second.seq, greaterThan(item.seq));
    store.removeMessages(bot, {second.seq});
    restarted.refresh(bot, removed: {second.seq});
    expect(store.questions(bot), isEmpty);
    expect(restarted.phone.decisions, 0);
  });

  test(
    'Only a unique typed choice is associated with a pending question',
    () async {
      final client = await waiting();
      client.response = ask(title: '晚饭吃什么？', answers: ['面条', '日料']);
      local.edit(bot, '再问一道');
      await local.send(bot);
      client.response = result('收到');
      local.edit(bot, '日料');
      await local.send(bot);
      expect(client.requests.last.body, isNot(contains('replyTo')));
      expect(store.questions(bot), hasLength(2));
      local.edit(bot, '火锅');
      await local.send(bot);
      expect(store.questions(bot).single.text, '晚饭吃什么？');
      expect(client.requests.last.body, contains('replyTo'));
      expect(local.phone.decisions, 1);
    },
  );

  testWidgets(
    'Recent reopens a local question and Ignore can be undone without a model call',
    (tester) async {
      final client = await waiting();
      await tester.pumpWidget(
        PhoneScope(
          runtime: local,
          child: const NewBot(language: 'zh', home: BotList()),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(String label) async {
        await tester.tap(find.text(label).first);
        await tester.pumpAndSettle();
      }

      await tap('近况');
      await tap(question);
      await tap('忽略');
      expect(title(question), findsNothing);
      await tap('撤销');
      expect(title(question), findsOneWidget);
      expect(client.requests, hasLength(1));
      expect(store.questions(bot), hasLength(1));
    },
  );

  testWidgets(
    'A failed reply can be retried without consuming the question or submitting the next draft',
    (tester) async {
      final client = await waiting();
      local.edit(bot, '明天的安排');
      await open(tester);
      await tester.tap(title(question));
      await tester.pumpAndSettle();
      client.response = TestResponse(503, '');
      await tester.tap(find.text('日料'));
      await tester.pumpAndSettle();
      expect(store.questions(bot), hasLength(1));
      expect(store.notes(bot), isEmpty);
      expect(store.bots.last.draft, '明天的安排');
      expect(local.failure, LocalFailure.cloud);
      client.response = result('选了日料。');
      await tester.tap(find.text('日料'));
      await tester.tap(find.text('日料'));
      await tester.pumpAndSettle();
      expect(client.requests, hasLength(3));
      expect(store.questions(bot), isEmpty);
      expect(
        store.history(bot).where((row) => row.isUser && row.text == '日料'),
        hasLength(1),
      );
      expect(store.bots.last.draft, '明天的安排');
    },
  );

  testWidgets(
    'An iOS local island gets the count without lunch content, then ends on completion',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final calls = <MethodCall>[];
      const channel = MethodChannel('newbot/island');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'take') return null;
        calls.add(call);
        return true;
      });
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final client = await waiting();
      await open(tester);
      final sync = calls.singleWhere((call) => call.method == 'sync');
      expect(sync.arguments, containsPair('count', 1));
      for (final detail in [bot, question, ...choices]) {
        expect(sync.arguments.toString(), isNot(contains(detail)));
      }
      expect(tester.widget<ChatHeader>(find.byType(ChatHeader)).live, isTrue);
      await tester.tap(title(question));
      await tester.pumpAndSettle();
      client.response = result('已记下。');
      await tester.tap(find.text('火锅'));
      await tester.pumpAndSettle();
      expect(calls.last.method, 'end');
      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = null;
    },
  );

  for (final api in [Api.messages, Api.responses]) {
    test(
      'A complete streamed question from the ${api.label} API has the same validated options',
      () async {
        final online = Online('https://example.test', 'model', 'test-key', api);
        final data = online.payload('choices', null, questions: true);
        expect(data['tools'], [containsPair('name', 'ask_user')]);
        expect(online.payload('Reply OK.', null), isNot(contains('tools')));
        final args = jsonEncode({'question': question, 'answers': choices});
        final calls = <Object>[
          if (api == Api.responses)
            {
              'type': 'response.completed',
              'response': {
                'output': [
                  {
                    'type': 'function_call',
                    'name': 'ask_user',
                    'arguments': args,
                  },
                ],
              },
            },
          if (api == Api.messages) ...[
            {
              'type': 'content_block_start',
              'index': 2,
              'content_block': {'type': 'tool_use', 'name': 'ask_user'},
            },
            for (final chunk in [args.substring(0, 10), args.substring(10)])
              {
                'type': 'content_block_delta',
                'index': 2,
                'delta': {'type': 'input_json_delta', 'partial_json': chunk},
              },
            {'type': 'content_block_stop', 'index': 2},
            {
              'type': 'message_delta',
              'delta': {'stop_reason': 'tool_use'},
            },
            {'type': 'message_stop'},
          ],
        ];
        final tool = AskUser();
        final parts = calls.map(
          (item) => utf8.encode('data: ${jsonEncode(item)}\n\n'),
        );
        await Online.decode(
          Stream.fromIterable(parts),
          null,
          api,
          tool,
        ).drain<void>();
        expect(tool.result?.text, question);
        expect(tool.result?.answers, choices);
      },
    );
  }

  test('Only an explicit tools rejection may retry text once with the same model and endpoint', () async {
    final client = await connectService(local);
    client.response = TestResponse(
      400,
      jsonEncode({
        'error': {'message': 'This model does not support tools.'},
      }),
    );
    local.edit(bot, 'hello');
    await local.send(bot);
    expect(client.requests, hasLength(2));
    expect(client.requests.first.uri, client.requests.last.uri);
    expect(client.requests.first.body, contains('"tools"'));
    expect(client.requests.last.body, isNot(contains('"tools"')));
    expect(client.requests.last.body, contains('"model":"test-model"'));
    expect(store.bots.last.draft, 'hello');
    for (final code in [400, 401, 403, 429, 500]) {
      final before = client.requests.length;
      client.response = TestResponse(
        code,
        jsonEncode({
          'error': {'message': 'Invalid model identifier'},
        }),
      );
      await local.send(bot);
      expect(client.requests, hasLength(before + 1));
    }
  });
}
