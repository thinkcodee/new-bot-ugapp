import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/chat/chrome.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';
import 'package:new_bot_mobile/pairing/remote_chat.dart';
import 'package:new_bot_mobile/pairing/session.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

import 'computer_link_test.dart' show TestTransport, invite;

void main() {
  const first = (seq: 1, at: 42, text: '下周先修什么？', answers: ['登录超时', '通知延迟']);
  const second = (seq: 2, at: 45, text: '哪天发版？', answers: ['周一', '周三']);
  const third = (seq: 3, at: 48, text: '要补充说明吗？', answers: ['需要', '不用']);
  const all = [first, second, third];
  const bot = Bot('chief', '产品助手');
  late ComputerLink link;
  late TestTransport host;

  var sequence = 0;
  void update(
    List<Question> questions, {
    Set<String> permissions = const {'read', 'history', 'send', 'decide'},
    String grant = 'one',
    List<Progress> tasks = const [],
  }) {
    host.feeds.single.add(
      Snapshot(
        sequence++,
        {bot.id: bot.name},
        (
          grant: grant,
          recipient: 'model.example.org',
          permissions: permissions,
          threads: {
            bot.id: (
              messages: [],
              tasks: tasks,
              questions: questions,
              reply: null,
            ),
          },
        ),
      ),
    );
  }

  Future<void> launch(WidgetTester tester, {double width = 390}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 820);
    addTearDown(tester.view.reset);
    sequence = 0;
    host = TestTransport();
    final store = PhoneStore.open(':memory:');
    addTearDown(store.close);
    link = ComputerLink(host, store: store);
    addTearDown(link.dispose);
    await link.pair(invite);
    link.rename('工作室 Mac');
    update(all);
    await tester.pumpWidget(
      NewBot(
        language: 'zh',
        home: RemoteChat(
          link: link,
          device: link.computer!,
          devices: [link.computer!],
          bot: bot,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'The centered title stays on one line and opening it does not move the composer',
    (tester) async {
      await launch(tester, width: 320);
      final header = find.byType(ChatHeader);
      final title = find.text('3 件等你决定');
      expect(tester.widget<Text>(title).maxLines, 1);
      expect(tester.getSize(header).height, lessThanOrEqualTo(56));
      expect(find.text('工作室 Mac'), findsNothing);
      final before = tester.getRect(find.byType(EditableText));
      await press(tester, '3 件等你决定');
      expect(tester.getRect(find.byType(EditableText)), before);
      expect(find.text(first.text), findsOneWidget);
      expect(find.text('工作室 Mac'), findsOneWidget);
      await tester.tapAt(const Offset(80, 520));
      await tester.pumpAndSettle();
      expect(find.text(first.text), findsNothing);
      update([second]);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.text(second.text)).maxLines, 1);
      update([]);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.text(bot.name)).center.dy,
        closeTo(tester.getRect(find.text('工作室 Mac')).center.dy, 1),
      );
    },
  );

  testWidgets(
    'Choosing from the list sends only this question and advances before the next snapshot',
    (tester) async {
      await launch(tester);
      await press(tester, '3 件等你决定');
      await press(tester, '1 / 3');
      await press(tester, second.text);
      await press(tester, '周三');
      expect(host.actions.single, containsPair('seq', 2));
      expect(host.actions.single, containsPair('at', 45));
      expect(host.actions.single, containsPair('text', '周三'));
      expect(find.text(third.text), findsOneWidget);
      await tester.drag(find.text(third.text), const Offset(160, 0));
      await tester.pumpAndSettle();
      expect(find.text(first.text), findsOneWidget);
      await press(tester, '登录超时');
      await press(tester, '需要');
      expect(host.actions.map((row) => row['seq']), [2, 1, 3]);
      expect(find.text('工作室 Mac'), findsOneWidget);
      expect(find.text(third.text), findsNothing);
      expect(find.text('需要'), findsOneWidget);
    },
  );

  testWidgets(
    'A written answer survives folding without taking the chat draft',
    (tester) async {
      await launch(tester);
      await tester.enterText(find.byType(EditableText), '普通草稿');
      await press(tester, '3 件等你决定');
      await press(tester, '自己写');
      await tester.enterText(find.byType(EditableText).last, '先查日志');
      await tester.tapAt(const Offset(80, 520));
      await tester.pumpAndSettle();
      await press(tester, '3 件等你决定');
      expect(find.text('先查日志'), findsOneWidget);
      await press(tester, '发送');
      expect(host.actions.single, containsPair('free', true));
      expect(host.actions.single, containsPair('text', '先查日志'));
      expect(link.computer!.thread(bot).draft, '普通草稿');
    },
  );

  testWidgets(
    'Ignoring can be undone for four seconds with the same question identity',
    (tester) async {
      await launch(tester);
      await press(tester, '3 件等你决定');
      await press(tester, '忽略');
      update([second, third]);
      await tester.pumpAndSettle();
      await press(tester, '撤销');
      expect(host.actions.last, {
        'kind': 'restore',
        'botId': bot.id,
        'seq': 1,
        'at': 42,
      });
      await press(tester, '忽略');
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('撤销'), findsNothing);
    },
  );

  testWidgets(
    'Read only questions have no actions and revoked content is removed immediately',
    (tester) async {
      await launch(tester);
      update(all, permissions: {'read'});
      await tester.pumpAndSettle();
      await press(tester, '3 件等你决定');
      expect(find.text(first.text), findsOneWidget);
      for (final text in ['登录超时', '自己写', '忽略']) {
        expect(find.text(text), findsNothing);
      }
      host.feeds.single.add(Failure(Problem.revoked));
      await tester.idle();
      await tester.pump();
      expect(find.text(first.text), findsNothing);
      expect(host.actions, isEmpty);
    },
  );

  testWidgets(
    'A compact question never reveals a long multi-line prompt and fits enlarged text',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await launch(tester, width: 320);
      await press(tester, '3 件等你决定');
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      const question = (
        seq: 12,
        at: 95,
        text: '有一项变更需要核对。\n你想用哪个版本？',
        answers: ['按原计划继续工作', '重新开始'],
      );
      update([question]);
      await tester.pumpAndSettle();
      expect(find.text(question.text), findsNothing);
      await press(tester, '1 件等你决定');
      expect(find.text(question.text), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Tasks yield to a question without interrupting the active input',
    (tester) async {
      await launch(tester);
      const tasks = [
        (
          id: 't1',
          title: '整理访谈',
          status: 'running',
          step: 1,
          stopping: false,
          result: null,
        ),
      ];
      update([], tasks: tasks);
      await tester.pump();
      await tester.pump();
      expect(find.text('整理访谈'), findsNWidgets(2));
      await tester.enterText(find.byType(EditableText), '聊天中');
      update(all, tasks: tasks);
      await tester.pumpAndSettle();
      expect(find.text('3 件等你决定'), findsOneWidget);
      expect(find.text('整理访谈'), findsOneWidget);
      expect(find.text(first.text), findsNothing);
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue,
      );
    },
  );

  testWidgets(
    'Losing history removes a free reply and undo, and an old button cannot answer a replacement',
    (tester) async {
      await launch(tester);
      await press(tester, '3 件等你决定');
      final previous = tester
          .widget<CupertinoButton>(
            find
                .ancestor(
                  of: find.text('登录超时'),
                  matching: find.byType(CupertinoButton),
                )
                .first,
          )
          .onPressed;
      await press(tester, '自己写');
      await tester.enterText(find.byType(EditableText).last, '不能发出的草稿');
      const replacement = (
        seq: 1,
        at: 42,
        text: '下周先修什么？',
        answers: ['支付', '评论'],
      );
      update(
        [replacement, second, third],
        permissions: {'read', 'decide', 'send'},
      );
      await tester.pumpAndSettle();
      expect(find.text('不能发出的草稿'), findsNothing);
      expect(find.text('自己写'), findsNothing);
      previous?.call();
      await tester.pumpAndSettle();
      expect(host.actions, isEmpty);
      await press(tester, '忽略');
      expect(host.actions.single, containsPair('kind', 'ignore'));
      expect(find.text('撤销'), findsNothing);
    },
  );

  testWidgets('A failed answer stays retryable, and two quick taps send once', (
    tester,
  ) async {
    await launch(tester);
    host.error = Problem.busy;
    await press(tester, '3 件等你决定');
    await press(tester, '登录超时');
    expect(find.text(first.text), findsOneWidget);
    expect(host.actions, hasLength(1));
    host.error = null;
    await tester.tap(find.text('登录超时'));
    await tester.tap(find.text('登录超时'));
    await tester.pumpAndSettle();
    expect(host.actions, hasLength(2));
    expect(host.actions.last['operation'], host.actions.first['operation']);
    expect(find.text(second.text), findsOneWidget);
  });

  testWidgets(
    'iOS receives only a count, localized labels and an opaque route, and ends after the last answer',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final calls = <MethodCall>[];
      const channel = MethodChannel('newbot/island');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls.add(call);
        return true;
      });
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await launch(tester);
      final sync = calls.single;
      expect(sync.method, 'sync');
      expect(
        sync.arguments,
        isA<Map<Object?, Object?>>()
            .having(
              (args) => args.keys,
              'keys',
              unorderedEquals(['count', 'summary', 'refresh', 'view', 'token']),
            )
            .having(
              (args) => args['token'],
              'token',
              matches(RegExp(r'^[a-f0-9]{32}$')),
            )
            .having((args) => args['count'], 'count', 3),
      );
      for (final detail in [
        first.text,
        first.answers.first,
        '工作室 Mac',
        bot.id,
        bot.name,
        invite.pin,
        'model.example.org',
      ]) {
        expect(sync.arguments.toString(), isNot(contains(detail)));
      }
      expect(tester.widget<ChatHeader>(find.byType(ChatHeader)).live, isTrue);
      update(all);
      await tester.pumpAndSettle();
      expect(calls, hasLength(1));
      update([second]);
      await tester.pumpAndSettle();
      expect(calls.last.arguments, containsPair('count', 1));
      await press(tester, second.text);
      await press(tester, '周三');
      expect(calls.last.method, 'end');
      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = null;
    },
  );
}
