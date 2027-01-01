import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/devices/bot_list.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/runtime/organization.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

void main() {
  late PhoneStore store;
  late PhoneRuntime local;
  setUp(() {
    store = PhoneStore.open(':memory:');
    local = PhoneRuntime(store);
    local.saveBot(null, 'Publisher', 'Drafts', '', style: 4, color: 0xff55cc66);
  });
  tearDown(() {
    local.dispose();
    store.close();
  });
  test(
    'Placement survives pinning, archival, trash, restart and group deletion',
    () {
      final bot = local.bots.last;
      final org = local.organization;
      final group = org.saveGroup(null, 'Project');
      org.move(bot.id, group);
      org.place(bot.id, Placement.pin);
      org.sort([bot.id, 'chief', 'secretary']);
      expect(org.pins(local.bots).first.id, bot.id);
      org.saveGroup(group, 'Release');
      expect(() => org.saveGroup(null, 'Release'), throwsFormatException);
      org.place(bot.id, Placement.archive);
      expect(local.dismiss(bot.id), true);
      final restored = PhoneRuntime(store);
      addTearDown(restored.dispose);
      expect(restored.bots.length, 2);
      restored.restore(bot.id);
      expect(restored.bots.last.color, bot.color);
      expect(restored.organization.groups[group], 'Release');
      expect(restored.organization.placement(bot.id), Placement.archive);
      restored.organization.place(bot.id, Placement.normal);
      expect(restored.organization.group(bot.id), group);
      restored.organization.deleteGroup(group);
      expect(restored.organization.group(bot.id), '');
      expect(restored.dismiss('chief'), false);
    },
  );
  testWidgets(
    'Swipe actions preserve drafts and require confirmation before removal',
    (tester) async {
      tester.view.physicalSize = const Size(375, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final bot = local.bots.last;
      local.edit(bot.id, 'Not sent');
      await tester.pumpWidget(
        PhoneScope(
          runtime: local,
          child: const NewBot(home: BotList()),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> press(String label) async {
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }

      Future<void> swipe(double amount) async {
        await tester.drag(find.text('Publisher'), Offset(amount, 0));
        await tester.pumpAndSettle();
      }

      await swipe(120);
      expect(local.organization.placement(bot.id), Placement.pin);
      await press('Undo');
      expect(local.organization.placement(bot.id), Placement.normal);
      await swipe(-150);
      await press('Archive');
      expect(local.organization.placement(bot.id), Placement.archive);
      expect(find.text('Publisher'), findsNothing);
      await press('Undo');
      await swipe(-150);
      await press('Delete');
      await press('Cancel');
      expect(local.bots.length, 3);
      await swipe(-150);
      await press('Delete');
      await press('Move to recycle bin');
      expect(local.bots.length, 2);
      expect(local.recoverable.single.bot.id, bot.id);
      await press('Undo');
      expect(local.phone.thread(Bot(bot.id, '')).draft, 'Not sent');
      expect(find.text('Publisher'), findsOneWidget);
    },
  );
}
