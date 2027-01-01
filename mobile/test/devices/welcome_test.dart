import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/pairing/phone_home.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

void main() {
  testWidgets(
    'An example needs a deliberate send and keeps chat, tasks and drafts untouched',
    (tester) async {
      final store = PhoneStore.open(':memory:');
      store.draft('chief', 'private');
      final local = PhoneRuntime(store);
      addTearDown(() {
        local.dispose();
        store.close();
      });
      await tester.pumpWidget(
        PhoneScope(
          runtime: local,
          child: const NewBot(
            language: 'zh',
            home: PhoneHome(transports: [], showWelcome: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap('用示例试一试');
      expect(find.text('本周用户反馈分析'), findsNothing);
      expect(find.byType(EditableText), findsOneWidget);
      await tap('发送示例要求');
      await tap('本周用户反馈分析');
      await tap('问题分布');
      expect(find.text('46'), findsOneWidget);
      await tap('跟进建议');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap('先看看 Bot');
      expect(store.option('welcome'), 'seen');
      expect(store.bots.first.draft, 'private');
      expect(store.messageCount, 0);
      expect(store.handoffs.pending(), isEmpty);
      expect(find.text('这台手机'), findsOneWidget);
    },
  );
}
