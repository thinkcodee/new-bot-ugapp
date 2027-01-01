import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart'
    show
        AppLifecycleState,
        CupertinoAlertDialog,
        CupertinoSwitch,
        Navigator,
        CupertinoPageRoute,
        Text;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/devices/bot_list.dart';
import 'package:new_bot_mobile/runtime/android_updates.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

import 'test_service.dart';

const header = {'schema': 1, 'channel': 'android-direct'};
const paused = {...header, 'available': false};
const latest = {
  ...header,
  'available': true,
  'versionName': '0.1.0',
  'versionCode': 29,
  'minSdk': 26,
  'abi': 'arm64-v8a',
  'bytes': 24800000,
  'sha256': '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
  'notes': {'zh-Hans': '改善断线后的重连体验', 'en': 'Improved reconnection.'},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('newbot/phone');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late PhoneStore store;
  late TestClient client;
  late AndroidUpdates updates;
  late Object build;
  final openings = <MethodCall>[];
  Future<void> Function()? install;
  late Completer<void> cancelled;
  setUp(() {
    store = PhoneStore.open(':memory:');
    client = installTestClient()
      ..response = TestResponse(200, jsonEncode(latest));
    updates = AndroidUpdates(store);
    openings.clear();
    install = null;
    build = {'versionCode': 28, 'sdk': 34, 'arm64': true};
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'version':
          return '1.0.0 (28)';
        case 'androidBuild':
          return build;
        case 'cancelAndroidUpdate':
          cancelled.complete();
          return null;
        case 'installAndroidUpdate':
          openings.add(call);
          await install?.call();
          return null;
        case 'openAndroidDownload':
          openings.add(call);
          return null;
        default:
          fail('Unexpected phone method ${call.method}');
      }
    });
  });
  tearDown(() {
    updates.dispose();
    store.close();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
    'Checks only the fixed endpoint without credentials or identifiers',
    () async {
      await updates.check();
      final request = client.requests.single;
      expect(
        request.uri.toString(),
        'https://www.newbot.app/m/android/v1/latest.json',
      );
      expect(request.method, 'GET');
      expect(request.body, isEmpty);
      expect(request.headers.values, isEmpty);
      expect(client.userAgent, isNull);
      expect(request.followRedirects, isFalse);
      expect(updates.result, isA<AndroidRelease>());
      expect(openings, isEmpty);
    },
  );

  test('Only a greater build number for the device can be installed', () async {
    for (final (version, sdk, arm64, result) in [
      (29, 34, true, UpdateStatus.current),
      (30, 34, true, UpdateStatus.older),
      (28, 25, true, UpdateStatus.incompatible),
      (28, 34, false, UpdateStatus.incompatible),
    ]) {
      build = {'versionCode': version, 'sdk': sdk, 'arm64': arm64};
      await updates.check();
      expect(updates.result, result);
    }
    expect(openings, isEmpty);
  });

  test('A paused manifest revokes the previous download', () async {
    await updates.check();
    client.response = TestResponse(200, jsonEncode(paused));
    await updates.check();
    expect(updates.result, UpdateStatus.paused);
  });

  test('An update cannot be installed without its digest', () async {
    client.response = TestResponse(
      200,
      jsonEncode({...latest}..remove('sha256')),
    );
    await updates.check();
    expect(updates.result, UpdateStatus.invalid);
  });

  test(
    'Malformed, unsupported or oversized manifests never offer a download',
    () async {
      for (final patch in <Map<String, Object?>>[
        {'schema': 1.0},
        {'schema': 2},
        {'channel': 'ios'},
        {'available': 'true'},
        {'versionName': '1.0'},
        {'versionName': '1.0.0000000000'},
        {'versionName': '1.0.1-beta'},
        {'versionCode': 2100000001},
        {'versionCode': '29'},
        {'versionCode': 29.0},
        {'versionCode': 0},
        {'minSdk': -1},
        {'bytes': 0},
        {'bytes': 134217729},
        {'abi': 'x86_64'},
        {'url': 'https://example.test/'},
        {'sha256': 'malformed'},
        {
          'notes': {'zh-Hans': '改善体验'},
        },
        {
          'notes': {'zh-Hans': '改善体验', 'en': ' '},
        },
        {
          'notes': {'zh-Hans': '改善体验', 'en': 'x' * 1001},
        },
        {
          'notes': {'zh-Hans': '改善体验', 'en': 'a\u202eb'},
        },
      ]) {
        client.response = TestResponse(200, jsonEncode({...latest, ...patch}));
        await updates.check();
        expect(updates.result, UpdateStatus.invalid, reason: patch.toString());
      }
      client.response = TestResponse.stream(
        () => Stream.fromIterable([' ' * 16384, jsonEncode(latest)]),
      );
      await updates.check();
      expect(updates.result, UpdateStatus.invalid);
    },
  );

  test('A bad native build cannot trigger a download check', () async {
    build = {'versionCode': '28', 'sdk': 34, 'arm64': true};
    await updates.check();
    expect(updates.result, UpdateStatus.unavailable);
    expect(client.requests, isEmpty);
  });

  test(
    'Manual checks distinguish redirects, offline, timeout and invalid data',
    () async {
      for (final (response, status) in [
        (TestResponse(302, jsonEncode(latest)), UpdateStatus.unavailable),
        (
          TestResponse.stream(
            () => Stream.error(const SocketException('offline')),
          ),
          UpdateStatus.offline,
        ),
        (
          TestResponse.stream(() => Stream.error(TimeoutException('slow'))),
          UpdateStatus.timeout,
        ),
        (TestResponse(200, 'not JSON'), UpdateStatus.invalid),
      ]) {
        client.response = response;
        await updates.check();
        expect(updates.result, status);
      }
      expect(client.requests, hasLength(4));
    },
  );

  test('A failed automatic check stays quiet and consumes the daily attempt across restarts', () async {
    expect(updates.isAutomatic, isTrue);
    client.response = TestResponse(503, '');
    await Future.wait([updates.resume(), updates.resume()]);
    expect(updates.result, isNull);
    updates.dispose();
    updates = AndroidUpdates(store);
    await updates.resume();
    expect(client.requests, hasLength(1));
    await updates.check();
    expect(client.requests, hasLength(2));
    expect(updates.result, UpdateStatus.unavailable);
    store.setOption('updates/attempt', '0');
    await updates.resume();
    expect(client.requests, hasLength(3));
  });

  test(
    'A recent update survives a restart but disappears after installation',
    () async {
      store.setOption('updates/automatic', 'on');
      await updates.resume();
      updates.dispose();
      updates = AndroidUpdates(store);
      await updates.resume();
      expect(updates.result, isA<AndroidRelease>());
      build = {'versionCode': 29, 'sdk': 34, 'arm64': true};
      updates.dispose();
      updates = AndroidUpdates(store);
      await updates.resume();
      expect(updates.result, isNot(isA<AndroidRelease>()));
      expect(client.requests, hasLength(1));
    },
  );

  Future<PhoneRuntime> home(
    WidgetTester tester,
    TargetPlatform platform,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    debugDefaultTargetPlatformOverride = platform;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final local = PhoneRuntime(store);
    addTearDown(local.dispose);
    await tester.pumpWidget(
      PhoneScope(
        runtime: local,
        child: NewBot(language: store.language, home: const BotList()),
      ),
    );
    await tester.pumpAndSettle();
    return local;
  }

  Future<void> settings(WidgetTester tester, TargetPlatform platform) async {
    await home(tester, platform);
    await tester.tap(find.text(store.language == 'zh' ? '设置' : 'Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(store.language == 'zh' ? '更新记录' : 'What’s new'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'A successful form result cannot authorize an automatic download',
    (tester) async {
      final local = await home(tester, TargetPlatform.android);
      final navigator = Navigator.of(tester.element(find.text('Settings')));
      final saved = navigator.push(
        CupertinoPageRoute<bool>(builder: (_) => const Text('Account form')),
      );
      await tester.pumpAndSettle();
      await local.updates?.resume();
      await tester.pumpAndSettle();
      navigator.pop(true);
      await tester.pumpAndSettle();
      expect(openings, isEmpty);
      expect(find.text('Account form'), findsNothing);
      expect(await saved, isTrue);
      expect(find.text('Update now'), findsOneWidget);
    },
  );
  testWidgets(
    'An unrelated true navigation result never authorizes installation',
    (tester) async {
      final local = await home(tester, TargetPlatform.android);
      await local.updates?.resume();
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('Update now'))).pop(true);
      await tester.pumpAndSettle();
      expect(openings, isEmpty);
    },
  );

  testWidgets('iOS keeps local release notes with no Android checks', (
    tester,
  ) async {
    await settings(tester, TargetPlatform.iOS);
    expect(find.text('Check for updates'), findsNothing);
    expect(client.requests, isEmpty);
  });

  test(
    'A stored opt-out survives restarts and does not block manual checks',
    () async {
      updates.setAutomatic(false);
      updates.dispose();
      updates = AndroidUpdates(store);
      await updates.resume();
      expect(client.requests, isEmpty);
      await updates.check();
      expect(updates.result, isA<AndroidRelease>());
    },
  );

  test('Deferring a release suppresses its restored prompt but leaves it in settings', () async {
    await updates.resume();
    final release = updates.takePrompt();
    expect(release, isNotNull);
    if (release != null) updates.defer(release);
    updates.dispose();
    updates = AndroidUpdates(store);
    await updates.resume();
    expect(updates.takePrompt(), isNull);
    expect(updates.hasUpdate, isTrue);
    expect(client.requests, hasLength(1));
  });

  test(
    'Turning off checks while a request is in flight prevents the prompt',
    () async {
      final pending = updates.resume();
      updates.setAutomatic(false);
      await pending;
      expect(updates.result, isNull);
      expect(updates.takePrompt(), isNull);
    },
  );

  final prompt = find.byType(CupertinoAlertDialog);
  Finder action(String label) =>
      find.descendant(of: prompt, matching: find.text(label));

  testWidgets(
    'An automatic check asks once per build and never downloads on postponement',
    (tester) async {
      store.language = 'zh';
      final local = await home(tester, TargetPlatform.android);
      await local.updates?.resume();
      await tester.pumpAndSettle();
      expect(prompt, findsOneWidget);
      expect(find.textContaining('0.1.0 (29)'), findsOneWidget);
      expect(find.textContaining('改善断线后的重连体验'), findsOneWidget);
      expect(action('立即更新'), findsOneWidget);
      await tester.tap(action('稍后再说'));
      await tester.pumpAndSettle();
      store.setOption('updates/attempt', '0');
      await local.updates?.resume();
      await tester.pumpAndSettle();
      expect(prompt, findsNothing);
      expect(local.updates?.hasUpdate, isTrue);
      client.response = TestResponse(
        200,
        jsonEncode({...latest, 'versionCode': 30}),
      );
      store.setOption('updates/attempt', '0');
      await local.updates?.resume();
      await tester.pumpAndSettle();
      expect(find.textContaining('0.1.0 (30)'), findsOneWidget);
      expect(openings, isEmpty);
    },
  );

  testWidgets(
    'A manual check can install a postponed update using only verified package fields',
    (tester) async {
      store.language = 'zh';
      await settings(tester, TargetPlatform.android);
      await tester.tap(find.text('检查更新'));
      await tester.pumpAndSettle();
      await tester.tap(action('稍后再说'));
      await tester.pumpAndSettle();
      expect(openings, isEmpty);
      final button = find.text('立即更新');
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(openings.single.method, 'installAndroidUpdate');
      expect(openings.single.arguments, {
        'versionName': '0.1.0',
        'versionCode': 29,
        'bytes': 24800000,
        'sha256': latest['sha256'],
      });
      expect(prompt, findsNothing);
    },
  );

  testWidgets(
    'An installation permission refusal offers a deliberate browser fallback',
    (tester) async {
      install = () async => throw PlatformException(code: 'updatePermission');
      final local = await home(tester, TargetPlatform.android);
      await local.updates?.resume();
      await tester.pumpAndSettle();
      await tester.tap(action('Update now'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Allow NewBot'), findsOneWidget);
      expect(openings, hasLength(1));
      await tester.tap(action('Open download page'));
      await tester.pumpAndSettle();
      expect(openings.last.method, 'openAndroidDownload');
      expect(openings.last.arguments, isNull);
    },
  );

  testWidgets(
    'Download progress is visible and cancelling leaves the current app running',
    (tester) async {
      cancelled = Completer<void>();
      install = () async {
        await cancelled.future;
        throw PlatformException(code: 'updateCancelled');
      };
      final local = await home(tester, TargetPlatform.android);
      await local.updates?.resume();
      await tester.pumpAndSettle();
      await tester.tap(action('Update now'));
      await tester.pumpAndSettle();
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          const MethodCall('androidUpdateProgress', 37),
        ),
        null,
      );
      await tester.pumpAndSettle();
      expect(find.text('Downloading 37%'), findsOneWidget);
      await tester.tap(action('Cancel'));
      await tester.pumpAndSettle();
      expect(cancelled.isCompleted, isTrue);
      expect(prompt, findsNothing);
      expect(local.updates?.hasUpdate, isTrue);
    },
  );

  testWidgets('A download can be retried after a network failure', (
    tester,
  ) async {
    install = () async => throw PlatformException(code: 'updateDownload');
    final local = await home(tester, TargetPlatform.android);
    await local.updates?.resume();
    await tester.pumpAndSettle();
    await tester.tap(action('Update now'));
    await tester.pumpAndSettle();
    expect(action('Retry'), findsOneWidget);
    install = null;
    await tester.tap(action('Retry'));
    await tester.pumpAndSettle();
    expect(prompt, findsNothing);
    expect(openings, hasLength(2));
  });

  testWidgets('The switch is on by default and re-enabling it starts a check', (
    tester,
  ) async {
    await settings(tester, TargetPlatform.android);
    expect(find.textContaining('www.newbot.app'), findsOneWidget);
    final toggle = find.byType(CupertinoSwitch);
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<CupertinoSwitch>(toggle).value, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await updates.resume();
    expect(client.requests, isEmpty);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(action('Update now'), findsOneWidget);
    expect(client.requests, hasLength(1));
  });

  testWidgets('Manual checks show the service pause and allow a retry', (
    tester,
  ) async {
    client.response = TestResponse(200, jsonEncode(paused));
    await settings(tester, TargetPlatform.android);
    await tester.tap(find.text('Check for updates'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Android downloads are paused'), findsOneWidget);
    expect(find.text('Open download page'), findsNothing);
    client.response = TestResponse(200, jsonEncode(latest));
    await tester.tap(find.text('Check for updates'));
    await tester.pumpAndSettle();
    expect(action('Update now'), findsOneWidget);
  });
}
