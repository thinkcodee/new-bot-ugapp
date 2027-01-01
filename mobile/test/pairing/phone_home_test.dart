import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/pairing/phone_home.dart';
import 'package:new_bot_mobile/pairing/phone_transport.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';

import 'computer_link_test.dart' show TestTransport, invite;

void main() {
  testWidgets(
    'Losing focus without going to the background never drops a live subscription',
    (tester) async {
      final transport = TestTransport()
        ..saved = Pairing(invite.host, invite.pin, invite.pin);
      await tester.pumpWidget(NewBot(home: PhoneHome(transports: [transport])));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      transport.feeds.last.add(Snapshot(0, {'chief': 'Shared'}));
      await tester.pump();
      for (var index = 0; index < 20; index++) {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
      }
      expect(transport.feeds, hasLength(1));
      expect(transport.feeds.single.hasListener, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(transport.feeds.single.hasListener, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(transport.feeds, hasLength(2));
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Android offers local scanning and keeps manual entry available',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await tester.pumpWidget(
        NewBot(home: PhoneHome(transports: [TestTransport()])),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Connect a computer'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Google ML Kit'), findsNothing);
      expect(find.textContaining('on this phone'), findsOneWidget);
      expect(find.byType(EditableText), findsNothing);
      await tester.ensureVisible(find.text('Enter manually'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enter manually'));
      await tester.pumpAndSettle();
      expect(find.byType(EditableText), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    },
  );
  testWidgets('A failed scan can be canceled and retried before pairing', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const channel = MethodChannel('newbot/pairing');
    final messenger = tester.binding.defaultBinaryMessenger;
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    });
    final results = <Object?>[
      PlatformException(code: 'permission'),
      PlatformException(code: 'cameraBusy'),
      null,
      'https://example.org',
      'NB1 ${invite.host} ${invite.pin} ${invite.nonce}',
    ];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'read') return null;
      expect(call.method, 'scan');
      final result = results.removeAt(0);
      if (result is PlatformException) throw result;
      return result;
    });
    await tester.pumpWidget(
      NewBot(home: PhoneHome(transports: [NativeTransport()])),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Connect a computer'));
    await tester.pumpAndSettle();
    Future<void> scan() async {
      await tester.tap(find.text('Scan QR code'));
      await tester.pumpAndSettle();
    }

    await scan();
    expect(find.textContaining('Allow camera access'), findsOneWidget);
    await scan();
    expect(find.textContaining('camera is in use'), findsOneWidget);
    await scan();
    expect(find.textContaining('camera is in use'), findsNothing);
    expect(find.text('Confirm and request access'), findsNothing);
    await scan();
    expect(find.textContaining('Invalid invitation'), findsOneWidget);
    await scan();
    expect(find.text('Confirm and request access'), findsOneWidget);
    expect(find.text(invite.host), findsOneWidget);
    expect(results, isEmpty);
    debugDefaultTargetPlatformOverride = null;
  });
  testWidgets(
    'A locked keychain keeps local bots available and offers a retry',
    (tester) async {
      final transport = TestTransport()..error = Problem.storage;
      await tester.pumpWidget(NewBot(home: PhoneHome(transports: [transport])));
      await tester.pumpAndSettle();
      expect(find.text('Main bot'), findsOneWidget);
      expect(find.bySemanticsLabel('Connect a computer'), findsNothing);
      transport.error = null;
      await tester.tap(find.text('Reconnect'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Connect a computer'), findsOneWidget);
    },
  );
  testWidgets(
    'Confirming the Mac shows only the approved names and never opens local chat for a remote bot',
    (tester) async {
      final transport = TestTransport();
      await tester.pumpWidget(NewBot(home: PhoneHome(transports: [transport])));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Connect a computer'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Enter manually'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enter manually'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(EditableText),
        'NB1 ${invite.host} ${invite.pin} ${invite.nonce}',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check computer'));
      await tester.pumpAndSettle();
      expect(transport.saved, isNull);
      await tester.tap(find.text('Confirm and request access'));
      await tester.pumpAndSettle();
      expect(transport.saved, isNotNull);
      transport.feeds.single.add(Snapshot(0, {'chief': 'Shared'}));
      await tester.pumpAndSettle();
      expect(find.text('Shared'), findsOneWidget);
      expect(find.text('Secretary bot'), findsNothing);
      await tester.tap(find.text('Shared'));
      await tester.pumpAndSettle();
      expect(find.byType(EditableText), findsNothing);
      expect(find.textContaining('Shared bots'), findsNothing);
      expect(find.bySemanticsLabel('Rename computer'), findsNothing);
      expect(find.text('Remove computer'), findsNothing);
      expect(find.textContaining('shares names only'), findsOneWidget);
    },
  );
}
