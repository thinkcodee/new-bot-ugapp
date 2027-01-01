import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/runtime/phone_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('newbot/phone');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  test(
    'The phone bridge only needs a database path and the app version',
    () async {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => switch (call.method) {
          'database' => ':memory:',
          'version' => '1.0 (1)',
          _ => fail('Unexpected platform call'),
        },
      );
      final store = await PhonePlatform.open();
      addTearDown(store.close);
      expect(store.bots.first.id, 'chief');
      expect(await PhonePlatform.version(), '1.0 (1)');
    },
  );
  test(
    'The bridge rejects invalid paths including a model descriptor',
    () async {
      for (final value in [
        '',
        {'path': ':memory:', 'model': 'old'},
      ]) {
        messenger.setMockMethodCallHandler(channel, (call) async => value);
        await expectLater(PhonePlatform.open(), throwsFormatException);
      }
    },
  );
}
