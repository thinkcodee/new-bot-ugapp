import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void phoneTestHost() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('newbot/phone'),
      (call) async => call.method == 'database' ? ':memory:' : false,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('newbot/pairing'),
      (call) async => null,
    );
  });
}

Future<void> enterPhone(WidgetTester tester, {bool chinese = false}) async {
  await tester.pumpAndSettle();
  expect(find.text(chinese ? '这台手机' : 'This phone'), findsOneWidget);
  expect(find.text(chinese ? '暂时跳过' : 'Skip for now'), findsNothing);
  expect(find.text(chinese ? '用示例试一试' : 'Try an example'), findsNothing);
}
