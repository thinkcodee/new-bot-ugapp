import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/devices/bot_list.dart';
import 'package:new_bot_mobile/devices/alert_target.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

import '../runtime/test_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('System alert routes are opaque, one-use, bounded and cleared when disabled', () {
    final store = PhoneStore.open(':memory:');
    addTearDown(store.close);
    const target = AlertTarget(
      'question',
      'chief',
      '42',
      pin: 'mac',
      grant: 'sensitive',
      at: 3,
    );
    final key = target.save(store);
    expect(key, matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(AlertTarget.take(store, 'unknown'), isNull);
    expect(AlertTarget.take(store, key)?.grant, 'sensitive');
    expect(AlertTarget.take(store, key), isNull);
    final first = target.save(store);
    for (var index = 0; index < 32; index++) {
      target.save(store);
    }
    expect(AlertTarget.take(store, first), isNull);
    final last = target.save(store);
    AlertTarget.clear(store);
    expect(AlertTarget.take(store, last), isNull);
  });
  testWidgets(
    'An in-app alert opens the finished task without asking for system permission',
    (tester) async {
      final store = PhoneStore.open(':memory:');
      final local = PhoneRuntime(store);
      addTearDown(() {
        local.dispose();
        store.close();
      });
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('newbot/alerts'),
        (call) async {
          calls.add(call.method);
          return null;
        },
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(
        PhoneScope(
          runtime: local,
          child: const NewBot(home: BotList()),
        ),
      );
      await tester.pumpAndSettle();
      await connectService(local, reply: 'Actual result');
      local.edit('chief', 'Real input');
      await local.send('chief', task: true);
      await tester.pumpAndSettle();
      await tester.tap(find.text('A task has finished'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Message and context'), findsOneWidget);
      expect(find.text('Real input'), findsOneWidget);
      expect(calls, isNot(contains('request')));
    },
  );
}
