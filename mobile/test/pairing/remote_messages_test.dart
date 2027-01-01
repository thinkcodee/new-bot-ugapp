import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/chat/reading.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';
import 'package:new_bot_mobile/pairing/remote_chat.dart';
import 'package:new_bot_mobile/pairing/session.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

import 'computer_link_test.dart' show TestTransport, invite;

class _Delayed extends TestTransport {
  var accepted = Completer<Frame>();
  @override
  Future<Frame> act(Pairing pairing, Map<String, Object> action) {
    actions.add(action);
    return accepted.future;
  }
}

Message message(int seq, String text, {bool mine = true}) => (
  id: '$seq',
  sequence: seq,
  text: text,
  isUser: mine,
  at: null,
  model: null,
);
Snapshot snapshot(
  int seq,
  List<Message> messages, {
  Set<String> permissions = const {'read', 'send'},
  List<Progress> tasks = const [],
  Reply? reply,
}) => Snapshot(
  seq,
  {'chief': 'Main'},
  (
    grant: 'one',
    recipient: permissions.contains('send') ? 'example.org' : null,
    permissions: permissions,
    threads: {
      'chief': (messages: messages, tasks: tasks, questions: [], reply: reply),
    },
  ),
);

void main() {
  late _Delayed transport;
  late ComputerLink link;
  late StreamController<Frame> feed;
  Future<void> open(WidgetTester tester, Snapshot initial) async {
    final store = PhoneStore.open(':memory:');
    addTearDown(store.close);
    transport = _Delayed();
    link = ComputerLink(transport, store: store);
    addTearDown(link.dispose);
    await link.pair(invite);
    feed = transport.feeds.single..add(initial);
    final device = link.computer!;
    await tester.pumpWidget(
      NewBot(
        home: RemoteChat(
          link: link,
          bot: Bot.chief,
          device: device,
          devices: [device],
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> send(WidgetTester tester) async {
    await tester.enterText(find.byType(EditableText), '你好');
    await tester.tap(find.bySemanticsLabel('Send'));
    await tester.pumpAndSettle();
  }

  final textOnly = find.textContaining('To start tasks or use tools');
  for (final permissions in [
    {'read', 'send'},
    {'read', 'send', 'core', 'handoff', 'reports'},
  ]) {
    testWidgets(
      'A long chat still explains text-only sending with $permissions',
      (tester) async {
        final messages = List.generate(
          maxRecentMessages,
          (index) => message(index + 1, 'Earlier message\n' * 8, mine: false),
        );
        await open(tester, snapshot(0, messages, permissions: permissions));
        expect(textOnly.hitTestable(), findsOneWidget);
        await send(tester);
        expect(transport.actions.single['kind'], 'send');
        expect(transport.actions.single, isNot(contains('desktop')));
        expect(
          transport.actions.single['useDuty'],
          permissions.contains('core') ? true : null,
        );
        transport.accepted.complete(Accepted('run'));
        await tester.pumpAndSettle();
        expect(textOnly.hitTestable(), findsOneWidget);
      },
    );
  }

  testWidgets('Regular sending uses computer tools only with explicit access', (
    tester,
  ) async {
    await open(
      tester,
      snapshot(0, [], permissions: {'read', 'send', 'core', 'execute'}),
    );
    expect(textOnly, findsNothing);
    expect(find.textContaining('run commands').hitTestable(), findsOneWidget);
    await send(tester);
    expect(transport.actions.single, containsPair('desktop', true));
    expect(transport.actions.single, isNot(contains('useDuty')));
    transport.accepted.complete(Accepted('run'));
    await tester.pumpAndSettle();
    feed.add(snapshot(1, []));
    await tester.pumpAndSettle();
    expect(textOnly.hitTestable(), findsOneWidget);
  });

  for (final before in [false, true]) {
    testWidgets(
      'A tap on the old composer never uses a new execution mode from $before',
      (tester) async {
        await open(
          tester,
          snapshot(0, [], permissions: {'read', 'send', if (before) 'execute'}),
        );
        await tester.enterText(find.byType(EditableText), 'Keep the draft');
        final button = find.bySemanticsLabel('Send');
        feed.add(
          snapshot(
            1,
            [],
            permissions: {'read', 'send', if (!before) 'execute'},
          ),
        );
        await tester.idle();
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(transport.actions, isEmpty);
        expect(link.computer!.thread(Bot.chief).draft, 'Keep the draft');
      },
    );

    testWidgets(
      'An unconfirmed message cannot switch execution mode from $before on retry',
      (tester) async {
        Set<String> access(bool enabled) => {
          'read',
          'send',
          if (enabled) 'execute',
        };
        await open(tester, snapshot(0, [], permissions: access(before)));
        await send(tester);
        transport.accepted.completeError(Problem.offline);
        await tester.pumpAndSettle();
        link.pause();
        link.resume();
        transport.feeds.last.add(snapshot(0, [], permissions: access(!before)));
        await tester.pumpAndSettle();
        transport.accepted = Completer<Frame>();
        await send(tester);
        expect(transport.actions, hasLength(1));
        expect(link.computer!.thread(Bot.chief).draft, '你好');
        expect(
          find.textContaining('Check the original message'),
          findsOneWidget,
        );
        await tester.enterText(find.byType(EditableText), 'A new message');
        await tester.tap(find.bySemanticsLabel('Send'));
        transport.accepted.complete(Accepted('run'));
        await tester.pumpAndSettle();
        expect(transport.actions.last['desktop'], before ? null : true);
      },
    );

    test(
      'A queued draft is retained if computer execution changes from $before',
      () async {
        final store = PhoneStore.open(':memory:');
        addTearDown(store.close);
        final host = TestTransport();
        final link = ComputerLink(host, store: store);
        addTearDown(link.dispose);
        await link.pair(invite);
        final feed = host.feeds.single;
        feed.add(
          snapshot(
            0,
            [],
            permissions: {'read', 'send', if (before) 'execute'},
            reply: (id: 'run', text: '...'),
          ),
        );
        await Future<void>.delayed(Duration.zero);
        link.edit('chief', 'Do the work');
        link.enqueue('chief');
        feed.add(
          snapshot(
            1,
            [],
            permissions: {'read', 'send', if (!before) 'execute'},
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(link.waiting('chief'), isFalse);
        expect(link.queued('chief'), 'Do the work');
        expect(host.actions, isEmpty);
      },
    );
  }

  testWidgets('Read-only access shows why sending is unavailable', (
    tester,
  ) async {
    await open(tester, snapshot(0, [], permissions: {'read'}));
    expect(
      find.textContaining('Check permissions and the main model').hitTestable(),
      findsOneWidget,
    );
    expect(textOnly, findsNothing);
    expect(find.byType(EditableText), findsNothing);
  });

  test('An answer and a task follow-up never overwrite an unconfirmed computer command', () async {
    final store = PhoneStore.open(':memory:');
    addTearDown(store.close);
    final host = TestTransport();
    final link = ComputerLink(host, store: store);
    addTearDown(link.dispose);
    await link.pair(invite);
    host.feeds.single.add(
      snapshot(
        0,
        [],
        permissions: {'read', 'send', 'execute', 'decide', 'history'},
      ),
    );
    await Future<void>.delayed(Duration.zero);
    link.edit('chief', 'Review the PR');
    host.error = Problem.offline;
    await expectLater(link.send('chief'), throwsA(Problem.offline));
    final command = host.actions.single;
    host.error = null;
    await link.send(
      'chief',
      question: (seq: 1, at: 2, text: 'Ready?', answers: ['Yes', 'No']),
      answer: 'Yes',
    );
    await link.send('chief', taskQuote: 't1', answer: 'Summarize');
    expect(link.computer!.thread(Bot.chief).draft, 'Review the PR');
    await link.send('chief');
    expect(host.actions.last, command);
    expect(link.computer!.thread(Bot.chief).draft, isEmpty);
  });

  testWidgets(
    'Reconnecting never shows the Wi-Fi error for an ordinary return to chat',
    (tester) async {
      await open(tester, snapshot(0, [message(1, 'First')]));
      link.pause();
      link.resume();
      await tester.pump();
      expect(find.textContaining('Check Wi-Fi'), findsNothing);
      expect(find.textContaining('Offline'), findsNothing);
      expect(find.text('First'), findsNothing);
      transport.feeds.last.add(snapshot(0, [message(2, 'Back')]));
      await tester.pumpAndSettle();
      expect(find.text('Back'), findsOneWidget);
    },
  );

  testWidgets(
    'A brief outage restores chat and drafts without showing a failure or resending',
    (tester) async {
      await open(tester, snapshot(0, [message(1, 'First')]));
      await tester.enterText(find.byType(EditableText), 'Draft');
      feed.addError(Problem.offline);
      await tester.pump();
      expect(find.textContaining('Check Wi-Fi'), findsNothing);
      expect(find.textContaining('Offline'), findsNothing);
      expect(find.text('First'), findsNothing);
      expect(link.session, isNull);
      await tester.pump(const Duration(milliseconds: 700));
      expect(transport.feeds, hasLength(2));
      transport.feeds.last.add(snapshot(0, [message(2, 'Back')]));
      await tester.pumpAndSettle();
      expect(find.text('Back'), findsOneWidget);
      expect(find.text('Draft'), findsOneWidget);
      expect(transport.actions, isEmpty);
      await tester.pump(const Duration(seconds: 10));
      expect(link.problem, isNull);
      expect(transport.feeds, hasLength(2));
      await tester.pumpWidget(const SizedBox());
      link.pause();
    },
  );

  testWidgets(
    'A prolonged outage shows one persistent retry option and allows immediate recovery',
    (tester) async {
      await open(tester, snapshot(0, []));
      unawaited(feed.close());
      await tester.pump();
      await tester.pump(const Duration(seconds: 7));
      await tester.pump();
      expect(find.textContaining('Check Wi-Fi'), findsOneWidget);
      transport.feeds.last.addError(Problem.offline);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(find.textContaining('Check Wi-Fi'), findsOneWidget);
      final count = transport.feeds.length;
      await tester.tap(find.text('Reconnect'));
      await tester.pump();
      expect(transport.feeds, hasLength(count + 1));
      transport.feeds.last.add(snapshot(0, [message(3, 'Restored')]));
      await tester.pumpAndSettle();
      expect(find.text('Restored'), findsOneWidget);
      await tester.pump(const Duration(seconds: 30));
      expect(transport.feeds, hasLength(count + 1));
      expect(find.textContaining('Check Wi-Fi'), findsNothing);
    },
  );

  Finder bubbles() =>
      find.descendant(of: find.byType(Bubble), matching: find.text('你好'));
  test(
    'Unconfirmed history stays bounded and is discarded on disconnect',
    () async {
      final store = PhoneStore.open(':memory:');
      addTearDown(store.close);
      final host = TestTransport();
      final connection = ComputerLink(host, store: store);
      addTearDown(connection.dispose);
      await connection.pair(invite);
      host.feeds.single.add(snapshot(0, []));
      await Future<void>.delayed(Duration.zero);
      for (var index = 0; index <= maxRecentMessages; index++) {
        connection.edit('chief', 'Note $index');
        await connection.send('chief');
      }
      final pending = connection.outgoing('chief');
      expect(pending, hasLength(maxRecentMessages));
      expect(pending.first.text, 'Note 1');
      connection.pause();
      expect(connection.outgoing('chief'), isEmpty);
      connection.resume();
      host.feeds.last.add(
        snapshot(0, [message(22, 'Note $maxRecentMessages')]),
      );
      await Future<void>.delayed(Duration.zero);
      expect(connection.outgoing('chief'), isEmpty);
      expect(
        connection.computer!.thread(Bot.chief).history.single.text,
        'Note $maxRecentMessages',
      );
    },
  );
  testWidgets(
    'A sent message is visible before the receipt and remains until the matching snapshot',
    (tester) async {
      await open(tester, snapshot(0, []));
      await send(tester);
      expect(bubbles().hitTestable(), findsOneWidget);
      expect(link.computer!.thread(Bot.chief).draft, isEmpty);
      transport.accepted.complete(Accepted('run'));
      await tester.pumpAndSettle();
      expect(bubbles().hitTestable(), findsOneWidget);
      expect(link.computer!.thread(Bot.chief).draft, isEmpty);
      feed.add(snapshot(1, []));
      await tester.pumpAndSettle();
      expect(bubbles(), findsOneWidget);
      feed.add(snapshot(2, [message(4, '你好'), message(5, '收到', mine: false)]));
      await tester.pumpAndSettle();
      expect(bubbles(), findsOneWidget);
      expect(find.text('收到'), findsOneWidget);
      expect(transport.actions, hasLength(1));
      feed.add(snapshot(3, []));
      await tester.pumpAndSettle();
      expect(bubbles(), findsNothing);
    },
  );
  testWidgets(
    'Retyping the same text during delivery preserves the next draft across sync',
    (tester) async {
      await open(tester, snapshot(0, []));
      await send(tester);
      await tester.enterText(find.byType(EditableText), '你好');
      transport.accepted.complete(Accepted('run'));
      await tester.pumpAndSettle();
      feed.add(snapshot(1, [message(1, '你好')]));
      await tester.pumpAndSettle();
      expect(link.computer!.thread(Bot.chief).draft, '你好');
      expect(bubbles(), findsOneWidget);
    },
  );
  testWidgets(
    'An earlier identical message and a snapshot arriving before acknowledgement stay distinct',
    (tester) async {
      await open(tester, snapshot(0, [message(1, '你好')]));
      await send(tester);
      expect(bubbles(), findsNWidgets(2));
      feed.add(snapshot(1, [message(1, '你好'), message(2, '你好')]));
      await tester.pumpAndSettle();
      transport.accepted.complete(Accepted('run'));
      await tester.pumpAndSettle();
      expect(bubbles(), findsNWidgets(2));
      link.pause();
      await tester.pumpAndSettle();
      expect(bubbles(), findsNothing);
    },
  );
  testWidgets(
    'Retrying after losing a receipt never adds a second copy of an already synced message',
    (tester) async {
      await open(tester, snapshot(0, []));
      await send(tester);
      transport.accepted.completeError(Problem.offline);
      await tester.pumpAndSettle();
      feed.add(snapshot(1, [message(1, '你好')]));
      await tester.pumpAndSettle();
      transport.accepted = Completer<Frame>();
      await send(tester);
      transport.accepted.complete(Accepted('same'));
      await tester.pumpAndSettle();
      expect(
        transport.actions.last['operation'],
        transport.actions.first['operation'],
      );
      expect(bubbles(), findsOneWidget);
    },
  );
  testWidgets(
    'A rejected message returns to the draft without a false sent bubble',
    (tester) async {
      await open(tester, snapshot(0, []));
      await send(tester);
      transport.accepted.completeError(Problem.denied);
      await tester.pumpAndSettle();
      expect(find.textContaining('Unconfirmed.').hitTestable(), findsOneWidget);
      expect(bubbles(), findsNothing);
      expect(link.computer!.thread(Bot.chief).draft, '你好');
    },
  );
  testWidgets('Recent task results do not displace the latest chat message', (
    tester,
  ) async {
    await open(
      tester,
      snapshot(
        0,
        [message(6, '你好')],
        tasks: [
          (
            id: 'task',
            title: 'Report',
            status: 'done',
            step: 1,
            stopping: false,
            result: 'Row\n' * 90,
          ),
        ],
      ),
    );
    expect(bubbles().hitTestable(), findsOneWidget);
  });
  testWidgets('The live computer reply renders Markdown as it arrives', (
    tester,
  ) async {
    await open(
      tester,
      snapshot(0, [], reply: (id: 'run', text: '## Progress\n\n**Ready**')),
    );
    expect(find.text('Progress', findRichText: true), findsWidgets);
    expect(find.text('Ready', findRichText: true), findsWidgets);
  });
  testWidgets(
    'The previous message remains recoverable after a rejected send while composing the next one',
    (tester) async {
      await open(tester, snapshot(0, []));
      await send(tester);
      await tester.enterText(find.byType(EditableText), 'next');
      transport.accepted.completeError(Problem.denied);
      await tester.pumpAndSettle();
      expect(find.textContaining('Unconfirmed.'), findsOneWidget);
      final thread = link.computer!.thread(Bot.chief);
      expect(thread.draft, 'next');
      expect(find.text('你好'), findsOneWidget);
      expect(find.text('Delivery unconfirmed'), findsOneWidget);
      final first = transport.actions.first['operation'];
      transport.accepted = Completer<Frame>();
      await tester.tap(find.bySemanticsLabel('Send'));
      await tester.pumpAndSettle();
      transport.accepted.complete(Accepted('second'));
      await tester.pumpAndSettle();
      transport.accepted = Completer<Frame>();
      link.pause();
      link.resume();
      transport.feeds.last.add(snapshot(0, []));
      await tester.pumpAndSettle();
      expect(find.text('你好'), findsOneWidget);
      await send(tester);
      final retry = transport.actions.last['operation'];
      transport.accepted.complete(Accepted('third'));
      await tester.pumpAndSettle();
      expect(retry, first);
      expect(find.text('Delivery unconfirmed'), findsNothing);
    },
  );

  testWidgets(
    'Discarding a lost receipt requires confirmation and preserves the newer draft',
    (tester) async {
      await open(tester, snapshot(0, []));
      await send(tester);
      await tester.enterText(find.byType(EditableText), 'next');
      transport.accepted.completeError(Problem.offline);
      await tester.pumpAndSettle();
      final remove = find.text('Delete local receipt');
      await tester.tap(remove);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('你好'), findsOneWidget);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      await tester.tap(remove.last);
      await tester.pumpAndSettle();
      expect(find.text('你好'), findsNothing);
      expect(find.text('next'), findsOneWidget);
      expect(transport.actions, hasLength(1));
    },
  );
}
