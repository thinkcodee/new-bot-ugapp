import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';
import 'package:pdfrx/pdfrx.dart' show Pdfrx;
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/chat/materials.dart';
import 'package:new_bot_mobile/chat/local_actions.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/chat/reading.dart';
import 'package:new_bot_mobile/runtime/accounts.dart';
import 'package:new_bot_mobile/settings/account_form.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

void main() {
  test(
    'A PDF shared as bytes without a filename yields its text layer',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      Pdfrx.cacheDirectoryPath = Directory.systemTemp.path;
      const pdf = '''
%PDF-1.4
1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj
2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj
3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 200 200]
/Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >> endobj
4 0 obj << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> endobj
5 0 obj << /Length 42 >> stream
BT /F1 12 Tf 20 50 Td (Shared text) Tj ET
endstream
endobj
trailer << /Root 1 0 R /Size 6 >>
%%EOF
''';
      final file = XFile.fromData(utf8.encode(pdf));
      expect((await readFile(file)).trim(), 'Shared text');
    },
  );
  late PhoneStore store;
  late PhoneRuntime local;
  setUp(() {
    store = PhoneStore.open(':memory:');
    addTearDown(store.close);
    local = PhoneRuntime(store);
    addTearDown(local.dispose);
  });
  Future<void> press(WidgetTester tester, String title) async {
    final item = find.text(title).last;
    await tester.ensureVisible(item);
    await tester.pumpAndSettle();
    await tester.tap(item);
    await tester.pumpAndSettle();
  }

  for (final file in [true, false]) {
    testWidgets(
      'Shared ${file ? 'document' : 'text'} requires an editable review and appends only to the chosen draft',
      (tester) async {
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(inbox, (call) async {
          expect(call.method, 'take');
          return file ? {'bytes': utf8.encode('Hello')} : {'text': 'Hello'};
        });
        addTearDown(() => messenger.setMockMethodCallHandler(inbox, null));
        local.edit('chief', 'Start');
        await tester.pumpWidget(const NewBot(home: Text('Inbox')));
        final completed = incomingMaterial(
          tester.element(find.text('Inbox')),
          local,
        );
        await tester.pumpAndSettle();
        await press(tester, 'Main bot · chief');
        expect(store.bots.first.draft, 'Start');
        expect(find.text('Hello'), findsOneWidget);
        await tester.enterText(find.byType(EditableText), 'Reviewed');
        await press(tester, 'Add to draft');
        await completed;
        expect(store.bots.first.draft, 'Start\nReviewed');
        expect(store.bots.last.draft, isEmpty);
        expect(store.history('chief'), isEmpty);
      },
    );
  }
  testWidgets('A quoted report can be edited before it enters a local draft', (
    tester,
  ) async {
    final guard = ValueNotifier(true);
    addTearDown(guard.dispose);
    await tester.pumpWidget(const NewBot(home: Text('Report')));
    final completed = quoteOnPhone(
      tester.element(find.text('Report')),
      local,
      'Confidential',
      guard,
      () => guard.value,
    );
    await tester.pumpAndSettle();
    await press(tester, 'Main bot · chief');
    await tester.enterText(find.byType(EditableText), 'Excerpt');
    await press(tester, 'Add to draft');
    await press(tester, 'OK');
    await completed;
    expect(store.bots.first.draft, 'Excerpt');
    expect(store.history('chief'), isEmpty);
  });
  testWidgets('Invalid model address keeps the local choice and the draft', (
    tester,
  ) async {
    local.edit('chief', 'Do not send');
    await tester.pumpWidget(NewBot(home: AccountForm(local, Service.custom)));
    await tester.pumpAndSettle();
    for (final row in [
      'Local',
      'http://example.org',
      'fake',
      'model',
    ].asMap().entries) {
      await tester.enterText(find.byType(EditableText).at(row.key), row.value);
    }
    await tester.drag(find.byType(ListView), const Offset(0, -450));
    await tester.pumpAndSettle();
    await press(tester, 'Test and add');
    expect(find.textContaining('Enter an HTTPS'), findsOneWidget);
    expect(local.recipient('chief'), isNull);
    expect(store.bots.first.draft, 'Do not send');
  });
  testWidgets(
    'The local actions save separate notes and flows, remember a preference and preview a new task',
    (tester) async {
      await tester.pumpWidget(const NewBot(home: Text('Chat')));
      local.edit('chief', 'Use dates');
      Future<void> chooseAction(String title) async {
        unawaited(
          localActions(
            tester.element(find.text('Chat')),
            local,
            Bot.chief,
            null,
          ),
        );
        await tester.pumpAndSettle();
        await press(tester, title);
      }

      for (final title in [
        'Save to library',
        'Save as flow',
        'Remember this',
      ]) {
        await chooseAction(title);
        await press(tester, 'Save');
        if (title != 'Remember this') await press(tester, 'OK');
      }
      expect(store.notes('chief', kind: 'note').single.body, 'Use dates');
      expect(store.notes('chief', kind: 'flow').single.body, 'Use dates');
      expect(store.bots.first.memory, 'Use dates');
      local.edit('chief', 'Schedule');
      await chooseAction('Apply flow');
      await press(tester, '2 · Use dates');
      await press(tester, 'Add to draft');
      expect(store.bots.first.draft, contains('Use dates'));
      expect(store.bots.first.draft, contains('Schedule'));
      await chooseAction('Organize text');
      await press(
        tester,
        'Extract tasks with owners and deadlines. Flag missing details.',
      );
      await press(tester, 'Add to draft');
      expect(store.bots.first.draft, contains('Extract tasks'));
      expect(store.history('chief'), isEmpty);
    },
  );

  testWidgets('Markdown never creates a network image or executable view', (
    tester,
  ) async {
    await tester.pumpWidget(
      const NewBot(
        home: Reader(
          'Source',
          '# Overview\n\n> Quoted\n\n```txt\nexample\n```\n\n|A|B|\n|-|-|\n|C|D|\n\n[read](https://example.org) ![remote](https://invalid.example/pixel)\n\n<script>bad()</script>',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNothing);
    expect(find.textContaining('Overview', findRichText: true), findsWidgets);
    expect(
      find.textContaining('example.org', findRichText: true),
      findsWidgets,
    );
  });
}
