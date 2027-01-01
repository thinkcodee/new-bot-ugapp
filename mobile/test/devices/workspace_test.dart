import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/devices/bot_list.dart';
import 'package:new_bot_mobile/devices/alert_target.dart';
import 'package:new_bot_mobile/devices/phone_guide.dart';
import 'package:new_bot_mobile/handoff/handoffs.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';
import 'package:new_bot_mobile/pairing/report_reader.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

import '../pairing/computer_link_test.dart' show TestTransport, invite;
import '../pairing/session_test.dart' show update;

void main() {
  late PhoneStore store;
  late PhoneRuntime local;
  late TestTransport host;
  late ComputerLink link;
  setUp(() {
    store = PhoneStore.open(':memory:');
    local = PhoneRuntime(store);
    host = TestTransport();
    link = ComputerLink(host, store: store);
  });
  tearDown(() {
    link.dispose();
    local.dispose();
    store.close();
  });
  Future<void> start(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      PhoneScope(
        runtime: local,
        child: ListenableBuilder(
          listenable: link,
          builder: (context, _) => NewBot(
            home: BotList(links: [link], computers: [?link.computer]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final item = find.text(label).last;
    await tester.ensureVisible(item);
    await tester.pumpAndSettle();
    await tester.tap(item);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Opening a distant match restores its context and latest jumps back to the bounded chat tail',
    (tester) async {
      store.finish('chief', 'older plan', 'exact original');
      for (var index = 0; index < 90; index++) {
        store.finish('chief', 'turn $index', 'reply $index');
      }
      local.refresh('chief');
      await start(tester);
      await tester.tap(
        find.bySemanticsLabel('Search bots, messages and files'),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), 'original');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      await tap(tester, 'exact original');
      expect(find.text('older plan'), findsOneWidget);
      expect(find.text('turn 89'), findsNothing);
      expect(store.searches, ['original']);
      await tap(tester, 'Back to latest');
      expect(find.text('turn 89'), findsOneWidget);
      expect(find.text('older plan'), findsNothing);
    },
  );

  testWidgets(
    'Separate decisions keep their exact references and reject stale choices',
    (tester) async {
      await link.pair(invite);
      final feed = host.feeds.single;
      final data = update('grant', 'Hello');
      final session = data.session!;
      session.permissions.add('decide');
      session.threads['chief'] = (
        messages: [],
        tasks: [],
        questions: [
          (seq: 2, at: 31, text: 'First?', answers: ['Monday', 'Friday']),
          (seq: 8, at: 71, text: 'Second?', answers: ['Now', 'Later']),
        ],
        reply: null,
      );
      feed.add(data);
      await tester.pump();
      await start(tester);
      await tap(tester, 'Activity');
      await tap(tester, 'Main');
      await tap(tester, 'Second?');
      expect(host.actions, isEmpty);
      await tap(tester, 'Later');
      expect(host.actions.single, containsPair('seq', 8));
      expect(host.actions.single, containsPair('at', 71));
      expect(store.guideDone('decide'), isTrue);
      await tap(tester, 'First?');
      feed.add(update('grant', 'Updated', 1));
      await tester.pumpAndSettle();
      expect(find.text('Friday'), findsNothing);
      expect(host.actions, hasLength(1));
    },
  );

  testWidgets(
    'Report sections keep fenced content and only a grant-scoped pointer is saved',
    (tester) async {
      await link.pair(invite);
      final data = update('scope', 'Hello');
      data.session!.permissions.add('history');
      host.feeds.single.add(data);
      await tester.pump();
      const report =
          '## Findings\nPrivate notes\n~~~\n## Code\n~~~\n## Actions\nNext steps';
      expect(reportParts(report, 'Part').map((e) => e.$1), [
        'Findings',
        'Actions',
      ]);
      await start(tester);
      final context = tester.element(find.byType(BotList));
      final route = readReport(context, link, 'chief', 't1', [
        (id: 't1', title: 'Test', kind: 'done', body: report),
      ], () => link.can('history'));
      await tester.pumpAndSettle();
      await tap(tester, 'Actions');
      expect(position(link)?.section, 1);
      final key = 'read/${link.computer!.id}/scope/report-position';
      expect(store.option(key), isNot(contains('Private notes')));
      host.feeds.single.add(update('scope', 'Hello', 1));
      await tester.pumpAndSettle();
      expect(position(link), isNull);
      expect(find.text('Next steps'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await route;
      store.clearComputer(link.computer!.id);
      expect(store.option(key), isNull);
    },
  );

  testWidgets(
    'Losing the source grant hides the report from a handoff and its confirmation even when the destination is online',
    (tester) async {
      await link.pair(invite);
      final source = update('scope', 'Hello');
      source.session!.permissions.add('history');
      host.feeds.single.add(source);
      final second = TestTransport()
        ..saved = Pairing(invite.host, 'other-computer', 'test');
      final target = ComputerLink(second, store: store);
      addTearDown(target.dispose);
      await target.restore();
      final receiving = update('receiver', 'Hi');
      receiving.session!.permissions.add('handoff');
      second.feeds.single.add(receiving);
      await tester.pump();
      final jobs = Handoffs(store.handoffs, [link, target]);
      addTearDown(jobs.dispose);
      await start(tester);
      final route = readReport(
        tester.element(find.byType(BotList)),
        link,
        'chief',
        't1',
        [(id: 't1', title: 'Report', kind: 'done', body: 'Private report')],
        () => link.can('history'),
        jobs: jobs,
      );
      await tester.pumpAndSettle();
      await tap(tester, 'Follow up on computer');
      await tap(tester, 'Send task to computer');
      await tap(tester, jobs.targets.single.label);
      await tap(tester, 'Review task');
      expect(find.textContaining('Private report'), findsWidgets);
      expect(find.text('Confirm task'), findsWidgets);
      host.feeds.single.add(update('scope', 'Hello', 1));
      await tester.pumpAndSettle();
      expect(find.textContaining('Private report'), findsNothing);
      expect(find.text('Confirm task'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.textContaining('Private report'), findsNothing);
      expect(find.byType(EditableText), findsNothing);
      expect(find.text('Review task'), findsNothing);
      expect(second.actions, isEmpty);
      expect(store.handoffs.recent(), isEmpty);
      for (var page = 0; page < 2; page++) {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      await route;
    },
  );

  testWidgets(
    'Preview opens a practice report without permission or growth credit, denial stays off',
    (tester) async {
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('newbot/alerts'),
        (call) async {
          calls.add(call.method);
          return call.method == 'request' ? false : null;
        },
      );
      await start(tester);
      await tap(tester, 'Settings');
      await tap(tester, 'Notifications');
      await tap(tester, 'Preview notification');
      await tap(tester, 'Preview notification');
      expect(find.text('Weekly feedback analysis'), findsOneWidget);
      expect(find.text('Try an example'), findsNothing);
      expect(completedSteps(local), 0);
      expect(calls, isNot(contains('request')));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CupertinoSwitch).last);
      await tester.pumpAndSettle();
      expect(calls.where((v) => v == 'request'), hasLength(1));
      expect(store.option('alert/system'), 'off');
      expect(
        find.textContaining('Allow them in system settings'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'A private reminder reopens only the saved current decision after resume',
    (tester) async {
      await link.pair(invite);
      final data = update('isolated', 'internal message');
      final session = data.session!;
      session.permissions.add('decide');
      session.threads['chief'] = (
        messages: [],
        tasks: [],
        questions: [
          (
            seq: 7,
            at: 35,
            text: 'Private decision?',
            answers: ['Proceed', 'Wait'],
          ),
        ],
        reply: null,
      );
      host.feeds.single.add(data);
      await tester.pump();
      local.change('alert/system', 'on');
      final scheduled = <MethodCall>[];
      String? token;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        alertChannel,
        (call) async {
          if (call.method == 'allowed') return true;
          if (call.method == 'schedule') {
            scheduled.add(call);
            token =
                (call.arguments as Map<Object?, Object?>)['token'] as String;
          }
          if (call.method == 'take') return token;
          return null;
        },
      );
      await start(tester);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
        await tester.pump();
      }
      expect(scheduled, hasLength(1));
      expect(
        scheduled.single.arguments.toString(),
        isNot(contains('Private decision')),
      );
      expect(
        scheduled.single.arguments.toString(),
        isNot(contains('isolated')),
      );
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.text('Private decision?'), findsOneWidget);
      expect(host.actions, isEmpty);
      expect(AlertTarget.take(store, token!), isNull);
    },
  );
}
