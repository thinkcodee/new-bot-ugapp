import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

import '../runtime/test_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Sending, failing and empty streams never grant first-reply credit',
    () async {
      final store = PhoneStore.open(':memory:');
      addTearDown(store.close);
      var result = '  ';
      final local = PhoneRuntime(store);
      addTearDown(local.dispose);
      local.edit('chief', 'One step');
      await local.send('chief');
      expect(store.guideDone('hello'), isFalse);
      final client = await connectService(
        local,
        stream: () => Stream.value(result),
      );
      await local.send('chief');
      expect(store.guideDone('hello'), isFalse);
      expect(store.messageCount, 0);
      result = 'A real answer';
      local.saveBot('chief', 'Main', '', '', address: 'Reader');
      await local.send('chief');
      expect(store.guideDone('hello'), isTrue);
      expect(client.requests.last.body, contains('Reader'));
      local.edit('secretary', 'Other');
      await local.send('secretary');
      expect(client.requests.last.body, isNot(contains('Reader')));
      expect(store.guideDone('hire'), isFalse);
      local.saveBot(null, 'Writer', 'Write a report', '');
      expect(store.guideDone('hire'), isTrue);
      store.keep('chief', 'summary');
      expect(store.guideDone('flow'), isFalse);
      store.keep('chief', 'Write steps', kind: 'flow');
      expect(store.guideDone('flow'), isTrue);
    },
  );
}
