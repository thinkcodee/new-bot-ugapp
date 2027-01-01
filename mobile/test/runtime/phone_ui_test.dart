import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/devices/bot_list.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

import 'test_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PhoneStore store;
  late PhoneRuntime local;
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
        child: const NewBot(home: BotList()),
      ),
    );
    await tester.pumpAndSettle();
  }

  final field = find.byType(EditableText);
  Future<StreamController<String>> send(WidgetTester tester) async {
    final stream = StreamController<String>();
    addTearDown(() => unawaited(stream.close()));
    await connectService(local, stream: () => stream.stream);
    await open(tester);
    await tester.tap(find.text('Main bot'));
    await tester.pumpAndSettle();
    await tester.enterText(field, 'First message');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Send'));
    await tester.pump();
    return stream;
  }

  testWidgets(
    'Send moves the text into one bubble and keeps the keyboard ready before the first reply',
    (tester) async {
      final stream = await send(tester);
      expect(find.text('First message'), findsOneWidget);
      expect(find.text('Message Main bot…'), findsOneWidget);
      expect(find.bySemanticsLabel('Hide keyboard'), findsOneWidget);
      await tester.enterText(field, 'Next draft');
      stream.add('Partial');
      await tester.pumpAndSettle();
      expect(find.text('Partial'), findsOneWidget);
      expect(find.text('Next draft'), findsOneWidget);
      unawaited(stream.close());
      await tester.pumpAndSettle();
      expect(find.text('Next draft'), findsOneWidget);
      expect(store.bots.first.draft, 'Next draft');
      expect(store.history('chief').first.text, 'First message');
    },
  );

  for (final stop in [true, false]) {
    testWidgets(
      '${stop ? 'Stopping' : 'A failed reply'} keeps the new draft and locates the original in the library',
      (tester) async {
        final stream = await send(tester);
        await tester.enterText(field, 'Next draft');
        if (stop) {
          await tester.tap(find.bySemanticsLabel('Stop'));
        } else {
          stream.addError(Exception());
        }
        await tester.pumpAndSettle();
        expect(find.text('Next draft'), findsOneWidget);
        expect(find.textContaining('library'), findsOneWidget);
        expect(store.notes('chief').single.body, 'First message');
        expect(store.history('chief'), isEmpty);
      },
    );
  }

  testWidgets(
    'A new bot saves its own profile, keeps a refused draft and can complete a short task',
    (tester) async {
      await open(tester);
      Future<void> press(String label) async {
        await tester.tap(find.bySemanticsLabel(label).last);
        await tester.pumpAndSettle();
      }

      await press('New bot');
      await tester.enterText(find.byType(EditableText).first, 'Editor');
      await tester.enterText(find.byType(EditableText).last, 'Local memory');
      await tester.pump();
      await press('Save');
      await press('Editor');
      await tester.enterText(find.byType(EditableText), 'Outline');
      await press('Send');
      expect(find.textContaining('Choose a model from +'), findsOneWidget);
      expect(store.bots.last.draft, 'Outline');
      await connectService(local, reply: 'Result');
      await tester.pumpAndSettle();
      await press('More actions');
      await tester.tap(find.text('Run short task'));
      await tester.pumpAndSettle();
      expect(find.text('Result'), findsOneWidget);
      expect(find.textContaining(' · test-model'), findsOneWidget);
      expect(find.textContaining('https://'), findsNothing);
      expect(store.bots.last.memory, 'Local memory');
      expect(store.bots.last.draft, isEmpty);
    },
  );
}
