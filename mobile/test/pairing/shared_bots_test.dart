import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';
import 'package:new_bot_mobile/pairing/shared_bots.dart';

import 'computer_link_test.dart' show TestTransport, invite;

void main() {
  testWidgets(
    'Pins follow computer order, other groups fold on the phone and a legacy connection stays readable',
    (tester) async {
      final transport = TestTransport();
      final link = ComputerLink(transport);
      addTearDown(link.dispose);
      await link.pair(invite);
      final feed = transport.feeds.single;
      final bots = {
        'first': 'First',
        'second': 'Second',
        'third': 'Third',
        'old': 'Old',
      };
      Snapshot frame(int seq) => Snapshot(
        seq,
        bots,
        (
          grant: 'one',
          recipient: null,
          permissions: {'read', 'history'},
          threads: {
            for (final id in bots.keys)
              id: (messages: [], tasks: [], reply: null, questions: []),
          },
        ),
        const {},
        seq == 2
            ? const []
            : const [
                (kind: 'pinned', name: null, ids: ['second', 'first']),
                (kind: 'section', name: 'Projects', ids: ['third']),
                (kind: 'archived', name: null, ids: ['old']),
              ],
      );
      feed.add(frame(0));
      await tester.pumpWidget(
        NewBot(
          home: ListenableBuilder(
            listenable: link,
            builder: (context, _) => SharedBots(
              link: link,
              devices: [link.computer!],
              onChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.text('Pinned bots')).dy, lessThan(44));
      expect(find.text('Shared bots'), findsNothing);
      expect(find.bySemanticsLabel('Rename computer'), findsNothing);
      expect(find.text('Remove computer'), findsNothing);
      expect(find.textContaining('Fees may apply'), findsNothing);
      expect(
        tester.getCenter(find.text('Second')).dx,
        lessThan(tester.getCenter(find.text('First')).dx),
      );
      expect(find.text('Third'), findsOneWidget);
      expect(find.text('Old'), findsNothing);
      await tester.tap(find.text('Projects'));
      await tester.pumpAndSettle();
      feed.add(frame(1));
      await tester.pumpAndSettle();
      expect(find.text('Third'), findsNothing);
      await tester.tap(find.text('Archive'));
      await tester.pumpAndSettle();
      expect(find.text('Old'), findsOneWidget);
      feed.add(frame(2));
      await tester.pumpAndSettle();
      expect(find.text('Projects'), findsNothing);
      expect(find.text('Third'), findsOneWidget);
      feed.addError(Problem.offline);
      await tester.pumpAndSettle();
      expect(find.text('Verifying computer…'), findsOneWidget);
      expect(find.text('Third'), findsNothing);
      await tester.pump(const Duration(milliseconds: 600));
      transport.feeds.last.add(frame(0));
      await tester.pumpAndSettle();
      expect(find.text('Projects'), findsOneWidget);
      expect(find.text('Third'), findsNothing);
      await tester.tap(find.text('Projects'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Third'));
      await tester.pumpAndSettle();
      expect(link.computer?.thread(link.bot('third')).isOpen, isTrue);
    },
  );
}
