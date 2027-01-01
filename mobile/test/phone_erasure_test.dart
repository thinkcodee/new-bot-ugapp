import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/main.dart' as app;
import 'package:new_bot_mobile/runtime/online.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

import 'phone_test_host.dart';

void main() {
  phoneTestHost();
  testWidgets('Upgrade copies and phone reset require separate confirmation', (
    tester,
  ) async {
    final folder = Directory.systemTemp.createTempSync('phone-erase-ui-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/phone.db';
    final original = PhoneStore.open(path);
    original.draft('chief', 'Private draft');
    original.close();
    final copy = File('$path.v6')..writeAsStringSync('upgrade copy');
    FlutterSecureStorage.setMockInitialValues({'provider.old': 'test'});
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('newbot/phone'),
      (call) async => call.method == 'database' ? path : 'test',
    );
    for (final name in ['pairing1', 'pairing2', 'pairing3', 'alerts']) {
      messenger.setMockMethodCallHandler(
        MethodChannel('newbot/$name'),
        (call) async => null,
      );
    }

    Future<void> select(String label) async {
      final target = find.text(label).last;
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    app.main();
    await enterPhone(tester);
    await select('Settings');
    await select('Data');
    await select('Delete upgrade backups');
    await select('Cancel');
    expect(copy.existsSync(), isTrue);
    await select('Delete upgrade backups');
    await select('Delete upgrade backups');
    expect(copy.existsSync(), isFalse);
    await select('Erase data on this phone');
    await select('Cancel');
    final before = PhoneStore.open(path);
    expect(before.bots.first.draft, 'Private draft');
    before.close();
    await select('Erase data on this phone');
    await select('Erase data on this phone');
    await enterPhone(tester);
    expect(await Online.vault.readAll(), isEmpty);
    final fresh = PhoneStore.open(path);
    expect(fresh.bots.first.draft, isEmpty);
    expect(fresh.erasePending, isFalse);
    fresh.close();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
