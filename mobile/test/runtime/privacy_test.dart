import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

import 'test_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PhoneStore store;
  late PhoneRuntime local;

  setUp(() {
    store = PhoneStore.open(':memory:');
    local = PhoneRuntime(store);
  });

  tearDown(() {
    local.dispose();
    store.close();
  });

  test('An existing photo draft is sent as pixels without EXIF', () async {
    final original = File(
      'android/app/src/main/res/mipmap-mdpi/ic_launcher.png',
    ).readAsBytesSync();
    expect(latin1.decode(original), contains('eXIf'));
    final client = await connectService(local);
    store.setOption(
      'image/chief',
      'data:image/png;base64,${base64Encode(original)}',
    );
    local.edit('chief', 'Describe');
    await local.send('chief');
    final request = jsonDecode(client.requests.single.body);
    final url = switch (request) {
      {'messages': [{'content': [_, {'image_url': {'url': String value}}]}]} =>
        value,
      _ => fail('Missing image in chat request'),
    };
    final data = UriData.parse(url).contentAsBytes();
    expect(data.take(4), [137, 80, 78, 71]);
    expect(latin1.decode(data), isNot(contains('eXIf')));
    expect(store.option('image/chief'), isEmpty);
  });

  test(
    'An unreadable picture never leaves the phone, even on a short task',
    () async {
      final client = await connectService(local);
      store.setOption('image/chief', 'data:image/png;base64,AA==');
      local.edit('chief', 'Keep my draft');
      await local.send('chief', task: true);
      expect(client.requests, isEmpty);
      expect(local.failure, LocalFailure.image);
      expect(local.phone.thread(const Bot('chief', '')).draft, 'Keep my draft');
      expect(store.option('image/chief'), isNotEmpty);
    },
  );
}
