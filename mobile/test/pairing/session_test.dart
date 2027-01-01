import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/pairing/remote_chat.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';
import 'package:new_bot_mobile/pairing/session.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

import 'computer_link_test.dart' show TestTransport, invite, sample, token;

Snapshot update(String grant, String text, [int sequence = 0]) => Snapshot(
  sequence,
  {'chief': 'Main'},
  (
    grant: grant,
    recipient: 'example.org',
    permissions: {'read', 'send'},
    threads: <String, SharedThread>{
      'chief': (
        messages: [
          (
            id: '1',
            sequence: 1,
            text: text,
            isUser: false,
            at: null,
            model: null,
          ),
        ],
        tasks: [],
        questions: [],
        reply: null,
      ),
    },
  ),
);

void main() {
  test(
    'Queued drafts merge for one bot and never auto-resume after disconnection',
    () async {
      final store = PhoneStore.open(':memory:');
      addTearDown(store.close);
      final transport = TestTransport();
      final link = ComputerLink(transport, store: store);
      addTearDown(link.dispose);
      await link.pair(invite);
      final feed = transport.feeds.single;
      Snapshot busy(int seq) {
        final snapshot = update('one', 'First', seq);
        snapshot.session!.permissions.add('handoff');
        final threads = snapshot.session!.threads;
        threads['chief'] = (
          messages: [],
          tasks: [],
          questions: [],
          reply: (id: 'run', text: '...'),
        );
        return snapshot;
      }

      feed.add(busy(0));
      await Future<void>.delayed(Duration.zero);
      link.edit('chief', 'one');
      link.enqueue('chief');
      link.edit('chief', 'two');
      link.enqueue('chief');
      expect(transport.actions, isEmpty);
      expect(link.queued('chief'), 'one\ntwo');
      feed.add(update('one', 'done', 1));
      final reading = link.act({'kind': 'lookup', 'botId': 'chief'});
      await reading;
      await Future<void>.delayed(Duration.zero);
      expect(transport.actions.last['text'], 'one\ntwo');
      expect(link.queued('chief'), isEmpty);
      feed.add(busy(2));
      await Future<void>.delayed(Duration.zero);
      link.edit('chief', 'three');
      link.enqueue('chief');
      link.pause();
      link.resume();
      transport.feeds.last.add(update('one', 'done'));
      await Future<void>.delayed(Duration.zero);
      expect(
        transport.actions.where((row) => row['kind'] == 'send'),
        hasLength(1),
      );
      link.cancelQueue('chief');
      expect(link.computer?.thread(Bot.chief).draft, 'three');
    },
  );

  test('Remote unread position survives opening a new link but never crosses grants', () async {
    final store = PhoneStore.open(':memory:');
    addTearDown(store.close);
    Future<ComputerLink> refresh(String grant, int seq) async {
      final transport = TestTransport();
      final link = ComputerLink(transport, store: store);
      addTearDown(link.dispose);
      await link.pair(invite);
      final frame = update(grant, 'New');
      frame.session!.threads['chief']!.messages[0] = (
        id: seq.toString(),
        sequence: seq,
        text: 'New',
        isUser: false,
        at: null,
        model: null,
      );
      transport.feeds.single.add(frame);
      await Future<void>.delayed(Duration.zero);
      return link;
    }

    final first = await refresh('one', 1);
    first.openChat(Bot.chief);
    first.pause();
    final next = await refresh('one', 2);
    expect(next.computer?.unread, 1);
    expect((await refresh('two', 2)).computer?.unread, 0);
  });

  testWidgets('Stopping uses the selected computer and requires confirmation', (
    tester,
  ) async {
    final first = TestTransport();
    final second = TestTransport();
    final link = ComputerLink(first);
    final other = ComputerLink(second);
    addTearDown(link.dispose);
    addTearDown(other.dispose);
    await link.pair(invite);
    await other.pair(invite);
    first.feeds.single.add(
      Snapshot(
        0,
        {'chief': 'Main'},
        (
          grant: 'one',
          recipient: null,
          permissions: {'read', 'stopTask'},
          threads: {
            'chief': (
              messages: [],
              questions: [],
              reply: null,
              tasks: [
                (
                  id: 'selected',
                  title: 'Check report',
                  status: 'running',
                  step: 1,
                  stopping: false,
                  result: null,
                ),
              ],
            ),
          },
        ),
      ),
    );
    final device = link.computer!;
    await tester.pumpWidget(
      NewBot(
        home: RemoteChat(
          link: link,
          device: device,
          devices: [device, other.computer!],
          bot: Bot.chief,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Check report'), findsNWidgets(2));
    await tester.tap(find.text('Stop'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(first.actions, isEmpty);
    await tester.tap(find.text('Stop').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(first.actions.single, {
      'kind': 'stopTask',
      'botId': 'chief',
      'taskId': 'selected',
    });
    expect(second.actions, isEmpty);
    expect(find.text('Stopped'), findsNothing);
    first.feeds.single.add(Failure(Problem.revoked));
    await tester.pumpAndSettle();
    expect(find.text('Check report'), findsNothing);
  });

  test('Two computers with the same bot isolate snapshots, drafts and lost receipts through reconnect', () async {
    final store = PhoneStore.open(':memory:');
    addTearDown(store.close);
    final first = TestTransport();
    final second = TestTransport()
      ..saved = Pairing(invite.host, sample(32).replaceFirst('A', 'B'), token);
    var left = ComputerLink(first, store: store);
    final right = ComputerLink(second, store: store);
    addTearDown(right.dispose);
    await left.pair(invite);
    await right.restore();
    first.feeds.single.add(update('one', 'First'));
    second.feeds.single.add(update('two', 'Second'));
    await Future<void>.delayed(Duration.zero);
    left.edit('chief', 'draft');
    right.edit('chief', 'different');
    first.error = Problem.offline;
    await expectLater(left.send('chief'), throwsA(Problem.offline));
    final operation = first.actions.single['operation'];
    left.dispose();
    left = ComputerLink(first, store: store);
    addTearDown(left.dispose);
    first.error = null;
    await left.restore();
    first.feeds.last.add(update('one', 'First'));
    await Future<void>.delayed(Duration.zero);
    expect(first.actions, hasLength(1));
    expect(left.computer?.thread(Bot.chief).draft, 'draft');
    await left.send('chief');
    expect(first.actions.last['operation'], operation);
    expect(second.actions, isEmpty);
    left.edit('chief', 'private');
    first.feeds.last.add(Failure(Problem.revoked));
    await Future<void>.delayed(Duration.zero);
    expect(left.computer?.thread(Bot.chief).draft, isEmpty);
    expect(left.computer?.thread(Bot.chief).history, isEmpty);
    expect(right.computer?.thread(Bot.chief).history.single.text, 'Second');
    expect(right.computer?.thread(Bot.chief).draft, 'different');
  });
}
