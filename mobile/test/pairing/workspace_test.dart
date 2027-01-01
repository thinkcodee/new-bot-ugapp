import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';
import 'package:new_bot_mobile/pairing/remote_chat.dart';
import 'package:new_bot_mobile/pairing/session.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

import 'computer_link_test.dart' show TestTransport, invite;

PanelItem row(String kind, String id, String title, [String body = '']) =>
    (kind: kind, id: id, title: title, body: body);

class Office extends TestTransport {
  @override
  Future<Frame> act(Pairing pairing, Map<String, Object> action) async {
    actions.add(action);
    if (action['kind'] == 'weekly' && action['version'] == null) {
      return PanelPage([
        row('schedule', 'v1', 'Trial', '2026-12-25T09:00:00.000Z'),
        row('source', '1', 'Trial', 'Snapshot'),
      ], null);
    }
    if (action['kind'] != 'inspect') return Accepted('T123');
    if (action['section'] == 'materials' && action['before'] == 2) {
      return PanelPage([row('file', 'later', 'Other.md')], null);
    }
    return PanelPage(switch (action['section']) {
      'history' => [row('user', '21', '1600000000000', 'Past')],
      'message' => [row('user', '21', '1600000000000', 'Unabridged')],
      'tasks' => [
        row('done', 'T1', 'First report'),
        row('running', 'T2', 'Live report'),
      ],
      'task' => [
        row(
          action['id'] == 'T1' ? 'done' : 'running',
          'T1',
          'Work',
          'Finished',
        ),
        row('time', '0', '10:00', 'T1.md'),
        row('weekly', 'T1', 'Work'),
        row('tool', '3', '2026-12-25T09:00:00.000Z', 'read_file'),
        row('team', 'second', 'Main → Writer'),
        row('revision', '1', 'Revision'),
        row('received', '0', '', 'Changes'),
      ],
      'source' => [row('source', 'id', 'Work', 'Source input')],
      'questions' => [
        row(
          'question',
          '41',
          '90',
          '{"question":"Publish?","answers":["Option 1","Option 2"]}',
        ),
      ],
      'core' => [
        row('duty', '1', 'Writer', 'Use dates'),
        row('flow', 'abc', 'Review', 'Write a list'),
        row('skill', 'skill', 'Planning', 'Plan'),
      ],
      'routines' => [row('enabled', 'v2', 'Monday', 'Run weekly')],
      'versions' => [row('version', 'old', '1700000000000', 'Old file')],
      'app' => [row('app', 'app', 'Report app', 'Static result')],
      'materials' => [
        row('file', 'doc', 'Notes.md'),
        row('app', 'app', 'Report app', 'v1'),
      ],
      'file' => [row('file', 'doc', 'Notes.md', 'Private file')],
      'web' => [row('web', 'search', 'search.example.org')],
      _ => throw Problem.invalid,
    }, action['section'] == 'materials' ? 2 : null);
  }
}

void main() {
  late ComputerLink link;
  late Office office;
  setUp(() {
    office = Office();
    final store = PhoneStore.open(':memory:');
    addTearDown(store.close);
    link = ComputerLink(office, store: store);
    addTearDown(link.dispose);
  });
  Future<void> launch(WidgetTester tester, {bool history = true}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(440, 1110);
    addTearDown(tester.view.reset);
    await link.pair(invite);
    office.feeds.single.add(
      Snapshot(
        0,
        {'chief': 'Main', 'second': 'Writer'},
        (
          grant: 'a',
          recipient: 'model.example.org',
          permissions: {
            'read',
            if (history) 'history',
            'stopTask',
            'core',
            'send',
            'amend',
            'handoff',
            'reports',
            'materials',
            'routines',
            'decide',
            'web',
            'team',
          },
          threads: <String, SharedThread>{
            for (final id in ['chief', 'second'])
              id: (
                messages: [],
                tasks: [],
                questions: [
                  (seq: 5, at: 42, text: 'Proceed?', answers: ['Yes', 'No']),
                ],
                reply: null,
              ),
          },
        ),
      ),
    );
    await tester.pumpWidget(
      NewBot(
        home: RemoteChat(
          link: link,
          device: link.computer!,
          devices: [link.computer!],
          bot: const Bot('chief', 'Main'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> press(
    WidgetTester tester,
    String label, {
    bool icon = false,
  }) async {
    final target =
        (icon ? find.bySemanticsLabel(label) : find.text(label)).last;
    expect(target, findsOneWidget, reason: label);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('A report without attachments never requests the library', (
    tester,
  ) async {
    await launch(tester);
    link.edit('chief', 'Draft a report');
    await press(tester, 'Bot panel', icon: true);
    await press(tester, 'Create report');
    await press(tester, 'Confirm task');
    expect(
      office.actions.any((action) => action['section'] == 'materials'),
      isFalse,
    );
    expect(office.actions.last['kind'], 'handoff');
  });

  testWidgets('Reports require access to the result before anything is sent', (
    tester,
  ) async {
    await launch(tester, history: false);
    await press(tester, 'Bot panel', icon: true);
    await press(tester, 'Create report');
    expect(find.textContaining('History'), findsOneWidget);
    expect(find.text('Confirm task'), findsNothing);
    expect(
      office.actions.any((action) => action['kind'] == 'handoff'),
      isFalse,
    );
  });

  testWidgets(
    'Review and send only the chosen flow, material and approved search query',
    (tester) async {
      await launch(tester);
      link.edit('chief', 'Build a report');
      await press(tester, 'Bot panel', icon: true);
      await press(tester, 'Create report');
      await press(tester, 'Review');
      await press(tester, 'Choose file');
      await press(tester, 'Notes.md');
      await press(tester, 'Load earlier');
      await press(tester, 'Other.md');
      await press(tester, 'Web search');
      await tester.enterText(find.byType(EditableText).last, 'Costs');
      await press(tester, 'Confirm task');
      expect(
        office.actions.last,
        containsPair('work', {
          'flow': 'abc',
          'files': ['doc', 'later'],
          'search': {'query': 'Costs', 'destination': 'search'},
        }),
      );
      expect(find.textContaining('T123'), findsOneWidget);
    },
  );
  testWidgets(
    'Read library details and immediately conceal them on revocation',
    (tester) async {
      await launch(tester);
      await press(tester, 'Bot panel', icon: true);
      await press(tester, 'Bot core');
      expect(find.text('Use dates'), findsOneWidget);
      await press(tester, 'Library');
      await press(tester, 'Notes.md');
      expect(find.text('Private file'), findsOneWidget);
      office.feeds.single.add(Failure(Problem.revoked));
      await tester.pumpAndSettle();
      expect(find.text('Private file'), findsNothing);
    },
  );
  testWidgets(
    'A previous version is scoped to the document and selection closes on revoke',
    (tester) async {
      await launch(tester);
      await press(tester, 'Bot panel', icon: true);
      await press(tester, 'Library');
      await press(tester, 'Notes.md');
      await press(tester, 'View changes');
      expect(office.actions.last['id'], 'doc');
      expect(find.textContaining('Old file', findRichText: true), findsWidgets);
      await press(tester, 'Select text');
      expect(find.textContaining('Old file'), findsWidgets);
      office.feeds.single.add(Failure(Problem.revoked));
      await tester.pumpAndSettle();
      expect(find.textContaining('Old file', findRichText: true), findsNothing);
    },
  );

  testWidgets('Quote an older message and answer an independent question', (
    tester,
  ) async {
    await launch(tester);
    await press(tester, 'Load earlier');
    expect(find.text('#21 · 2020-09-13 20:26'), findsOneWidget);
    await press(tester, 'Past');
    await press(tester, 'Quote');
    expect(find.text('Unabridged'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'More');
    await press(tester, 'Send', icon: true);
    expect(office.actions.last['quote'], 21);
    expect(office.actions.last['historical'], true);
    await press(tester, 'Proceed?');
    await press(tester, 'Yes');
    expect(office.actions.last['kind'], 'answer');
  });
  testWidgets(
    'The task view lists the step and asks the executing bot for details',
    (tester) async {
      await launch(tester);
      await press(tester, 'Bot panel', icon: true);
      await press(tester, 'First report');
      expect(
        find.textContaining('read_file', findRichText: true),
        findsWidgets,
      );
      await press(tester, 'Ask about this result');
      await tester.enterText(find.byType(EditableText), 'Why?');
      await press(tester, 'Send');
      expect(
        office.actions,
        contains(
          allOf(
            containsPair('botId', 'second'),
            containsPair('taskQuote', 'T1'),
          ),
        ),
      );
    },
  );
  testWidgets(
    'The task view refreshes an active job and stops only after confirmation',
    (tester) async {
      await launch(tester);
      await press(tester, 'Bot panel', icon: true);
      await press(tester, 'Live report');
      await press(tester, 'Refresh');
      expect(
        office.actions.where((row) => row['section'] == 'task'),
        hasLength(2),
      );
      await press(tester, 'Stop');
      expect(office.actions.last['kind'], 'inspect');
      await press(tester, 'Stop');
      expect(
        office.actions,
        contains(
          equals({'kind': 'stopTask', 'botId': 'chief', 'taskId': 'T2'}),
        ),
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('The task sources and static mini app data are read on demand', (
    tester,
  ) async {
    await launch(tester);
    await press(tester, 'Bot panel', icon: true);
    await press(tester, 'First report');
    await press(tester, 'Sources');
    expect(find.text('Source input'), findsOneWidget);
    for (var index = 0; index < 2; index++) {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    await press(tester, 'Library');
    await press(tester, 'Mini apps · Report app');
    expect(find.text('Static result'), findsOneWidget);
  });

  testWidgets('Task revisions are tied to the opened task and revision', (
    tester,
  ) async {
    await launch(tester);
    await press(tester, 'Bot panel', icon: true);
    await press(tester, 'Live report');
    await press(tester, 'Change instructions');
    await tester.enterText(find.byType(EditableText), 'Use prices');
    await press(tester, 'Send');
    expect(office.actions.singleWhere((action) => action['kind'] == 'amend'), {
      'kind': 'amend',
      'botId': 'chief',
      'taskId': 'T2',
      'revision': 1,
      'change': 'Use prices',
    });
  });
  testWidgets(
    'Preview three times before scheduling, then submit the inspected version',
    (tester) async {
      await launch(tester);
      await press(tester, 'Bot panel', icon: true);
      await press(tester, 'First report');
      await press(tester, 'Repeat weekly');
      await press(tester, 'Fri');
      await press(tester, 'Review content');
      expect(office.actions.last['version'], isNull);
      await press(tester, 'Repeat weekly');
      expect(office.actions.last['version'], 'v1');
    },
  );
  testWidgets(
    'Pause after confirmation and answer a question outside the recent list',
    (tester) async {
      await launch(tester);
      await press(tester, 'Bot panel', icon: true);
      await press(tester, 'Routines · Monday · Pause');
      await press(tester, 'Pause');
      expect(
        office.actions,
        contains(
          equals({
            'kind': 'toggle',
            'botId': 'chief',
            'id': 'v2',
            'enabled': false,
          }),
        ),
      );
      await press(tester, 'Awaiting you');
      await press(tester, 'Publish?');
      await press(tester, 'Option 1');
      expect(
        office.actions
            .where((action) => action['kind'] == 'answer')
            .single['seq'],
        41,
      );
    },
  );
}
