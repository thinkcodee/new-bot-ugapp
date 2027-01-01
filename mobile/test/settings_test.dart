import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/devices/bot_list.dart';
import 'package:new_bot_mobile/devices/navigation.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

import 'pairing/computer_link_test.dart' show TestTransport, invite;
import 'pairing/session_test.dart' show update;
import 'phone_test_host.dart';

import 'runtime/test_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  phoneTestHost();
  late PhoneStore store;
  late PhoneRuntime local;
  setUp(() {
    store = PhoneStore.open(':memory:');
    local = PhoneRuntime(store);
  });
  tearDown(() {
    local.dispose();
    store.close();
  });
  Future<void> start(
    WidgetTester tester, {
    List<ComputerLink> links = const [],
  }) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      PhoneScope(
        runtime: local,
        child: ListenableBuilder(
          listenable: Listenable.merge([local, ...links]),
          builder: (context, _) => NewBot(
            language: store.language,
            home: BotList(
              links: links,
              computers: [for (final link in links) ?link.computer],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    if (find.text(text).evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        find.text(text),
        150,
        scrollable: find.byType(Scrollable).first,
      );
    }
    final findText = find.text(text).last;
    await tester.ensureVisible(findText);
    await tester.pumpAndSettle();
    await tester.tap(findText);
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    Navigator.of(tester.element(find.byType(CupertinoPageScaffold).last)).pop();
    await tester.pumpAndSettle();
  }

  testWidgets('Device settings can rename and remove the selected computer', (
    tester,
  ) async {
    final transport = TestTransport();
    final link = ComputerLink(transport, store: store);
    addTearDown(link.dispose);
    await link.pair(invite);
    store.setOption('device', invite.pin);
    transport.feeds.single.add(Snapshot(0, {'chief': 'Shared'}));
    await start(tester, links: [link]);
    expect(find.text('Shared'), findsOneWidget);
    await tap(tester, 'Settings');
    await tap(tester, 'Devices');
    await tap(tester, 'Permissions');
    await tap(tester, 'Rename computer');
    await tester.enterText(find.byType(EditableText), 'Work Mac');
    await tap(tester, 'Save');
    expect(find.text('Work Mac'), findsOneWidget);
    await tap(tester, 'Remove computer');
    expect(transport.saved, isNotNull);
    await tap(tester, 'Remove computer');
    expect(transport.saved, isNull);
    await back(tester);
    await tap(tester, 'Bot');
    expect(find.text('Shared'), findsNothing);
    expect(find.text('This phone'), findsOneWidget);
  });

  testWidgets(
    'Permanent deletion requires confirmation and cancel preserves data',
    (tester) async {
      local.saveBot('gone', 'Gone', 'Duty', 'Private');
      local.dismiss('gone');
      await start(tester);
      await tap(tester, 'Settings');
      await tap(tester, 'Bot recycle bin');
      await tap(tester, 'Delete permanently');
      await tap(tester, 'Cancel');
      expect(local.recoverable.single.bot.id, 'gone');
      await tap(tester, 'Delete permanently');
      await tap(tester, 'Delete permanently');
      expect(store.bots.map((bot) => bot.id), isNot(contains('gone')));
      expect(find.text('Gone'), findsNothing);
    },
  );

  testWidgets(
    'Home tabs hide in chat, retain drafts, update appearance and filter settings',
    (tester) async {
      await start(tester);
      expect(find.byType(Navigation), findsOneWidget);
      await tap(tester, 'Main bot');
      expect(find.byType(Navigation), findsNothing);
      await tester.enterText(find.byType(EditableText), 'Tomorrow');
      await back(tester);
      await tap(tester, 'Settings');
      await tap(tester, 'General');
      await tap(tester, 'Dark');
      await tap(tester, 'Large');
      await tap(tester, 'Bot color');
      expect(store.option('bubble'), 'bot');
      expect(
        CupertinoTheme.brightnessOf(tester.element(find.text('General'))),
        Brightness.dark,
      );
      expect(
        MediaQuery.textScalerOf(
          tester.element(find.text('Your meeting notes are ready.')),
        ).scale(10),
        11,
      );
      await tap(tester, '简体中文');
      await back(tester);
      await tester.tap(find.bySemanticsLabel('搜索设置'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), '授权');
      await tester.pumpAndSettle();
      expect(find.text('设备'), findsOneWidget);
      expect(find.text('用量'), findsNothing);
      await tap(tester, '设备');
      expect(find.text('尚未配对电脑'), findsOneWidget);
      await back(tester);
      await tap(tester, 'Bot');
      await tap(tester, '主 Bot');
      expect(find.text('Tomorrow'), findsOneWidget);
    },
  );
  testWidgets(
    'A paused guide stays out of the bot list and settings without losing progress',
    (tester) async {
      store.setOption('welcome', 'seen');
      store.setOption('guide', 'paused');
      store.markGuide('hello');
      await start(tester);
      expect(find.text('Main bot'), findsOneWidget);
      expect(find.text('Resume guide'), findsNothing);
      await tap(tester, 'Settings');
      expect(find.text('Getting started'), findsNothing);
      await tester.tap(find.bySemanticsLabel('Search settings'));
      await tester.pumpAndSettle();
      for (final term in ['Getting started', 'Phone guide', 'Try an example']) {
        await tester.enterText(find.byType(EditableText), term);
        await tester.pumpAndSettle();
        expect(find.text('No matches'), findsOneWidget, reason: term);
      }
      expect(store.option('guide'), 'paused');
      expect(store.guideDone('hello'), isTrue);
    },
  );
  testWidgets(
    'Settings detail pages can be reached on a small screen with large system text',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      store.language = 'zh';
      local.saveBot('one', '会议助手', 'duty', '');
      local.dismiss('one');
      await start(tester);
      await tap(tester, '设置');
      expect(find.text('新手体验'), findsNothing);
      for (final name in [
        '通用',
        '模型服务',
        '通知',
        '设备',
        '连接器',
        '数据',
        '隐私政策',
        'Bot 回收站',
        '用量',
        '社区与反馈',
        '更新记录',
      ]) {
        await tester.scrollUntilVisible(
          find.text(name),
          name == '更新记录' ? -240 : 240,
          scrollable: find.byType(Scrollable).first,
        );
        await tap(tester, name);
        expect(find.byType(Navigation), findsNothing);
        switch (name) {
          case '通用':
            await tap(tester, '特大');
          case '通知':
            await tester.tap(find.byType(CupertinoSwitch).first);
            await tester.pumpAndSettle();
            expect(store.option('alert/question'), 'off');
          case '设备':
            expect(find.text('尚未配对电脑'), findsOneWidget);
          case 'Bot 回收站':
            await tap(tester, '恢复');
            expect(local.bots.last.id, 'one');
          case '用量':
            await tap(tester, '近 7 天');
          case '社区与反馈':
            await tester.enterText(find.byType(EditableText), 'Private review');
            await tap(tester, '保存草稿');
            expect(store.option('feedback'), 'Private review');
        }
        expect(tester.takeException(), isNull, reason: name);
        await back(tester);
      }
    },
  );
  testWidgets(
    'Activity shows local tasks, keeps the bottom bar out of details and respects alert settings',
    (tester) async {
      await start(tester);
      await connectService(local, reply: 'Summary');
      local.edit('chief', 'Test');
      await local.send('chief', task: true);
      await tester.pumpAndSettle();
      expect(find.text('A task has finished'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tap(tester, 'Activity');
      await tap(tester, 'Tasks');
      await tap(tester, 'Summary');
      expect(find.byType(Navigation), findsNothing);
      await back(tester);
      await tap(tester, 'Awaiting you');
      expect(find.text('Summary'), findsNothing);
      local.change('alert/task', 'off');
      local.edit('chief', 'Test');
      await local.send('chief', task: true);
      await tester.pumpAndSettle();
      expect(find.text('A task has finished'), findsNothing);
    },
  );
  testWidgets(
    'Activity shows only the current grant and opens pending questions without sending a reply',
    (tester) async {
      final transport = TestTransport();
      final link = ComputerLink(transport, store: store);
      addTearDown(link.dispose);
      await link.pair(invite);
      final feed = transport.feeds.single;
      feed.add(update('test', 'hello'));
      await start(tester, links: [link]);
      final next = update('test', 'hello', 1);
      next.session!.threads['chief'] = (
        messages: [],
        tasks: [],
        questions: [
          (seq: 1, at: 2, text: 'Ship now?', answers: ['Wait', 'Send']),
        ],
        reply: null,
      );
      feed.add(next);
      await tester.pumpAndSettle();
      expect(find.text('1'), findsOneWidget);
      expect(find.text('A new question needs your decision'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tap(tester, 'Activity');
      await tap(tester, 'Ship now?');
      expect(find.text('Ship now?'), findsOneWidget);
      await back(tester);
      feed.add(Snapshot(2, {'chief': 'Main'}));
      await tester.pumpAndSettle();
      expect(find.text('Ship now?'), findsNothing);
      expect(find.text('1'), findsNothing);
      expect(transport.actions, isEmpty);
    },
  );
}
