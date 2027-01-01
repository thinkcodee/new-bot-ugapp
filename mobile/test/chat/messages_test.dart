import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/chat/reading.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/devices/bot_list.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

void main() {
  late PhoneStore store;
  Future<void> open(WidgetTester tester) async {
    store = PhoneStore.open(':memory:');
    store.finish('chief', 'Question', 'Answer');
    store.finish('secretary', 'Elsewhere', 'Private');
    store.setOption(
      'online/chief',
      'new-model · https://example.test/chat/completions',
    );
    store.draft('chief', 'Draft');
    final runtime = PhoneRuntime(store);
    addTearDown(() {
      runtime.dispose();
      store.close();
    });
    await tester.pumpWidget(
      PhoneScope(
        runtime: runtime,
        child: const NewBot(home: BotList()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Main bot'));
    await tester.pumpAndSettle();
  }

  Future<void> swipe(WidgetTester tester, String body) async {
    await tester.drag(find.text(body), const Offset(-110, 0));
    await tester.pumpAndSettle();
    expect(find.text('Delete').hitTestable(), findsOneWidget);
  }

  testWidgets('Chat keeps endpoints and the short task out of the composer', (
    tester,
  ) async {
    await open(tester);
    expect(find.textContaining('https://'), findsNothing);
    expect(find.textContaining('new-model'), findsNothing);
    expect(find.bySemanticsLabel('Run short task'), findsNothing);
    expect(find.textContaining(RegExp(r'Today \d\d:\d\d')), findsNWidgets(2));
    await tester.tap(find.bySemanticsLabel('More actions'));
    await tester.pumpAndSettle();
    expect(find.text('Run short task').hitTestable(), findsOneWidget);
    expect(find.text('Choose model'), findsOneWidget);
  });
  testWidgets(
    'Only holding a bubble opens Share and only its body enters the system sheet',
    (tester) async {
      await open(tester);
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async {
          calls.add(call);
          return 'ok';
        },
      );
      await tester.tap(find.text('Answer'));
      await tester.pumpAndSettle();
      expect(find.text('Share'), findsNothing);
      await tester.longPress(find.text('Answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share'));
      await tester.pumpAndSettle();
      expect(calls.single.method, 'share');
      expect(calls.single.arguments, containsPair('text', 'Answer'));
      expect(store.bots.first.draft, 'Draft');
    },
  );
  testWidgets(
    'Swiping never deletes until confirmed and affects only the selected message',
    (tester) async {
      await open(tester);
      await swipe(tester, 'Question');
      await tester.tap(find.text('Delete').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(store.history('chief'), hasLength(2));
      await swipe(tester, 'Answer');
      await tester.tap(find.text('Delete').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();
      expect(find.text('Answer'), findsNothing);
      expect(store.history('chief').single.text, 'Question');
      expect(store.history('secretary'), hasLength(2));
      expect(store.bots.first.draft, 'Draft');
    },
  );

  testWidgets('Message dates use Beijing midnight across a year change', (
    tester,
  ) async {
    await open(tester);
    final strings = Strings.of(tester.element(find.text('Answer')));
    final now = DateTime.utc(2026, 12, 31, 16, 8);
    String time(DateTime stamp) =>
        messageTime(strings, stamp.millisecondsSinceEpoch ~/ 1000, now: now);
    expect(time(now), 'Today 00:08');
    expect(time(DateTime.utc(2026, 12, 31, 15, 59, 59)), 'Yesterday 23:59');
    expect(time(DateTime.utc(2026, 12, 31, 16)), 'Today 00:00');
    expect(time(now.subtract(const Duration(minutes: 10))), 'Yesterday 23:58');
    expect(time(now.subtract(const Duration(days: 2))), '2026/12/30 00:08');
  });
  testWidgets(
    'A second swipe or outside tap closes the first action without deleting',
    (tester) async {
      await open(tester);
      await swipe(tester, 'Question');
      await swipe(tester, 'Answer');
      await tester.tap(find.text('Question'));
      await tester.pumpAndSettle();
      expect(find.text('Delete'), findsNothing);
      expect(store.history('chief'), hasLength(2));
    },
  );
  testWidgets(
    'Holding a bubble starts multi-select and tapping another adds it to the deletion',
    (tester) async {
      await open(tester);
      await tester.longPress(find.text('Answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Question'));
      await tester.pumpAndSettle();
      expect(find.text('More actions (2)'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();
      expect(store.history('chief'), isEmpty);
      expect(store.history('secretary'), hasLength(2));
      expect(find.text('Draft'), findsOneWidget);
    },
  );
}
