import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/phone_transport.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const methods = MethodChannel('newbot/pairing');
  const connection = EventChannel('newbot/connection');
  final transport = NativeTransport();
  final pin = base64Url.encode(List.filled(32, 1)).replaceAll('=', '');
  final token = base64Url.encode(List.filled(32, 2)).replaceAll('=', '');
  final nonce = base64Url.encode(List.filled(16, 3)).replaceAll('=', '');
  final invite = Invitation.parse('NB1 192.168.1.3 $pin $nonce');
  final pairing = Pairing(invite.host, pin, token);

  Map<String, Object?> batch(int offset, List<String> ids) => {
    'kind': 'session',
    'protocol': 5,
    'seq': 0,
    'batch': {'offset': offset, 'total': 9},
    'grant': '04c4c89e-b4fb-48f2-b70d-1545d58085c7',
    'recipient': null,
    'permissions': ['read', 'history'],
    'bots': [
      for (final id in ids) {'id': id, 'name': id},
    ],
    'threads': [
      for (final id in ids)
        {
          'id': id,
          'messages': <Object>[],
          'tasks': <Object>[],
          'questions': <Object>[],
          'reply': null,
          'profile': {'color': '#123456', 'level': 5, 'shape': 'blob'},
        },
    ],
  };
  final first = batch(0, List.generate(8, (index) => 'bot$index'));
  final last = batch(8, ['bot8']);
  Stream<Frame> watch(List<Map<String, Object?>> frames, {bool close = true}) {
    messenger.setMockStreamHandler(
      connection,
      MockStreamHandler.inline(
        onListen: (_, events) {
          for (final frame in frames) {
            events.success(utf8.encode(jsonEncode(frame)));
          }
          if (close) events.endOfStream();
        },
      ),
    );
    return transport.watch(pairing);
  }

  test('Late LAN errors and end events cannot interrupt the Tailscale stream in the same slot', () async {
    const lan = EventChannel('newbot/connection2');
    const tailscale = EventChannel('newbot/tailscale2');
    final remoteToken = base64Url
        .encode(List.filled(32, 4))
        .replaceAll('=', '');
    final remote = Pairing('100.74.25.36', pin, remoteToken);
    final saved = pairing.withTailscale(remote);
    final transport = NativeTransport('2');
    final link = ComputerLink(transport);
    addTearDown(link.dispose);
    messenger.setMockMethodCallHandler(
      const MethodChannel('newbot/pairing2'),
      (call) async => saved.encode(),
    );
    final calls = <Object?>[];
    late MockStreamHandlerEventSink previous;
    messenger.setMockStreamHandler(
      lan,
      MockStreamHandler.inline(
        onListen: (arguments, events) {
          calls.add(arguments);
          previous = events;
        },
      ),
    );
    messenger.setMockStreamHandler(
      tailscale,
      MockStreamHandler.inline(
        onListen: (arguments, events) {
          calls.add(arguments);
          if (arguments case {'operation': 'forget'}) {
            events.success(utf8.encode('{"kind":"removed"}'));
          } else {
            events.success(
              utf8.encode(
                jsonEncode({
                  ...batch(0, []),
                  'batch': {'offset': 0, 'total': 0},
                  'permissions': ['read'],
                }),
              ),
            );
          }
        },
      ),
    );
    await link.restore();
    await Future<void>.delayed(Duration.zero);
    previous.error(code: 'offline');
    await Future<void>.delayed(Duration.zero);
    expect(link.viaTailscale, isTrue);
    previous.error(code: 'identity');
    previous.endOfStream();
    await Future<void>.delayed(Duration.zero);
    expect(link.viaTailscale, isTrue);
    expect(link.problem, isNull);
    await link.forget();
    expect(calls, hasLength(3));
    expect(calls.first, containsPair('token', pairing.token));
    for (final arguments in calls.skip(1)) {
      expect(arguments, containsPair('host', remote.host));
      expect(arguments, containsPair('token', remote.token));
    }
    expect(calls[1], containsPair('operation', 'bots'));
    expect(calls.last, containsPair('operation', 'forget'));
  });

  test('Tailscale supports protocol 6 groups, profiles and all Mac permissions across batches', () async {
    const permissions = [
      'read',
      'send',
      'stopReply',
      'stopTask',
      'decide',
      'handoff',
      'history',
      'core',
      'materials',
      'amend',
      'routines',
      'reports',
      'web',
      'team',
    ];
    final remote = Pairing('100.74.25.36', pin, pin);
    final saved = pairing.withTailscale(remote);
    final link = ComputerLink(NativeTransport('3'));
    addTearDown(link.dispose);
    messenger.setMockMethodCallHandler(
      const MethodChannel('newbot/pairing3'),
      (call) async => saved.encode(),
    );
    messenger.setMockStreamHandler(
      const EventChannel('newbot/connection3'),
      MockStreamHandler.inline(
        onListen: (_, events) => events.error(code: 'offline'),
      ),
    );
    messenger.setMockStreamHandler(
      const EventChannel('newbot/tailscale3'),
      MockStreamHandler.inline(
        onListen: (_, events) {
          for (final part in [first, last]) {
            events.success(
              utf8.encode(
                jsonEncode({
                  ...part,
                  'protocol': 6,
                  'recipient': 'example.org',
                  'permissions': permissions,
                  if (part == first)
                    'groups': [
                      {
                        'kind': 'pinned',
                        'ids': ['bot8', 'bot0'],
                      },
                      {
                        'kind': 'section',
                        'name': 'Team',
                        'ids': List.generate(7, (i) => 'bot${i + 1}'),
                      },
                    ],
                }),
              ),
            );
          }
        },
      ),
    );
    await link.restore();
    await Future<void>.delayed(Duration.zero);
    expect(link.viaTailscale, isTrue);
    expect(link.session?.permissions, permissions.toSet());
    expect(link.groups.first.ids, ['bot8', 'bot0']);
    expect(link.groups.last.name, 'Team');
    final profile = link.bot('bot8');
    expect(profile.style, 2);
    expect(profile.level, 5);
    expect(profile.color, 0xff123456);
  });

  testWidgets(
    'A first LAN batch stops the fallback timer but no partial snapshot is published',
    (tester) async {
      final saved = pairing.withTailscale(Pairing('100.74.25.36', pin, pin));
      messenger.setMockMethodCallHandler(
        methods,
        (call) async => saved.encode(),
      );
      final routes = <Object?>[];
      late void Function(int offset) send;
      messenger.setMockStreamHandler(
        connection,
        MockStreamHandler.inline(
          onListen: (args, events) {
            routes.add(args);
            send = (offset) {
              final ids = List.generate(
                offset == 200 ? 1 : 8,
                (index) => 'bot${index + offset}',
              );
              events.success(
                utf8.encode(
                  jsonEncode({
                    ...batch(offset, ids),
                    'batch': {'offset': offset, 'total': 201},
                  }),
                ),
              );
            };
          },
        ),
      );
      final link = ComputerLink(transport);
      await link.restore();
      await tester.pump(const Duration(seconds: 1));
      send(0);
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(routes, hasLength(1));
      expect(link.names, isEmpty);
      for (var offset = 8; offset <= 200; offset += 8) {
        send(offset);
      }
      await tester.pump();
      expect(link.names, hasLength(201));
      expect(link.computer?.isOnline, isTrue);
      expect(link.viaTailscale, isFalse);
      link.dispose();
      await tester.pump();
    },
  );

  test('A phone publishes only complete snapshots, including bots in later batches', () async {
    final snapshot = await watch([first, last]).single;
    if (snapshot is! Snapshot) fail('Expected a complete session');
    expect(snapshot.bots.keys, List.generate(9, (index) => 'bot$index'));
    expect(snapshot.session?.threads.keys, snapshot.bots.keys);
    expect(snapshot.profiles.keys, snapshot.bots.keys);
    expect(await watch([first]).isEmpty, isTrue);
    expect(request['versions'], [7, 6, 5, 4, 3, 2, 1]);
  });

  test(
    'Protocol 7 allows computer execution without sharing history or groups',
    () async {
      final frame = {
        ...batch(0, const []),
        'protocol': 7,
        'batch': {'offset': 0, 'total': 0},
        'permissions': ['read', 'send', 'execute'],
        'recipient': 'example.org',
      };
      final snapshot = await watch([frame]).single;
      if (snapshot is! Snapshot) fail('Expected a complete session');
      expect(snapshot.groups, isEmpty);
      expect(snapshot.session?.permissions, contains('execute'));
      for (final invalid in [
        {...frame, 'protocol': 5},
        {...frame, 'groups': <Object>[]},
        {
          ...frame,
          'permissions': ['read', 'execute'],
        },
        {
          ...frame,
          'permissions': ['read', 'history', 'send', 'execute'],
        },
      ]) {
        expect(() => parseFrame(invalid), throwsFormatException);
      }
    },
  );

  test(
    'Group order spans batches and a foreign bot or mixed protocol is rejected',
    () async {
      final grouped = {
        ...first,
        'protocol': 6,
        'groups': [
          {
            'kind': 'pinned',
            'ids': ['bot8', 'bot0'],
          },
          {
            'kind': 'section',
            'name': 'Team',
            'ids': List.generate(7, (i) => 'bot${i + 1}'),
          },
        ],
      };
      final end = {...last, 'protocol': 6};
      final snapshot = await watch([grouped, end]).single;
      if (snapshot is! Snapshot) fail('Expected snapshot');
      expect(snapshot.groups.first.ids, ['bot8', 'bot0']);
      expect(snapshot.groups.last.name, 'Team');
      final desktop = await watch([
        for (final frame in [grouped, end])
          {
            ...frame,
            'protocol': 7,
            'permissions': ['read', 'history', 'send', 'execute'],
          },
      ]).single;
      if (desktop is! Snapshot) fail('Expected grouped computer session');
      expect(desktop.groups.first.ids, snapshot.groups.first.ids);
      expect(desktop.session?.permissions, contains('execute'));
      for (final frame in [
        last,
        {
          ...batch(8, ['outsider']),
          'protocol': 6,
        },
      ]) {
        await expectLater(
          watch([grouped, frame], close: false).first,
          throwsA(Problem.invalid),
        );
      }
    },
  );

  test('The next snapshot drops bots no longer shared and leaves the previous one intact', () async {
    final frames = await watch([
      first,
      last,
      {
        ...batch(0, []),
        'seq': 1,
        'batch': {'offset': 0, 'total': 0},
      },
    ]).toList();
    expect(frames, hasLength(2));
    if (frames case [Snapshot previous, Snapshot current]) {
      expect(previous.session?.threads, hasLength(9));
      expect(current.sequence, 1);
      expect(current.bots, isEmpty);
      expect(current.profiles, isEmpty);
      expect(current.session?.threads, isEmpty);
    } else {
      fail('Expected two complete sessions');
    }
  });

  test(
    'A missing, duplicate or mismatched batch cannot mix bots or permissions',
    () async {
      for (final part in [
        first,
        batch(8, ['bot0']),
        {...last, 'seq': 1},
        {...last, 'recipient': 'example.org'},
        {
          ...last,
          'permissions': ['read', 'history', 'send'],
        },
        {...last, 'grant': '04c4c89e-b4fb-48f2-b70d-1545d58085c8'},
      ]) {
        await expectLater(
          watch([first, part], close: false).first,
          throwsA(Problem.invalid),
        );
      }
      await expectLater(
        watch([last], close: false).first,
        throwsA(Problem.invalid),
      );
    },
  );

  tearDown(() {
    messenger.setMockMethodCallHandler(methods, null);
    messenger.setMockStreamHandler(connection, null);
  });

  test(
    'A pairing round-trips through the keychain and can be removed',
    () async {
      String? item;
      messenger.setMockMethodCallHandler(methods, (call) async {
        switch (call.method) {
          case 'save':
            if (call.arguments case String value) {
              item = value;
            } else {
              fail('Expected encoded keychain data');
            }
          case 'read':
            return item;
          case 'remove':
            item = null;
          default:
            fail('Unexpected call');
        }
        return null;
      });
      expect(await transport.read(), isNull);
      await transport.save(pairing);
      expect((await transport.read())?.encode(), pairing.encode());
      await transport.remove();
      expect(await transport.read(), isNull);
    },
  );

  test(
    'Camera denial, contention, startup failure and cancellation are distinct',
    () async {
      const labels = (prompt: 'Scan', cancel: 'Cancel');
      String? issue = 'permission';
      messenger.setMockMethodCallHandler(methods, (call) async {
        expect(call.method, 'scan');
        expect(call.arguments, {'prompt': 'Scan', 'cancel': 'Cancel'});
        if (issue case final code?) throw PlatformException(code: code);
        return null;
      });
      await expectLater(transport.scan(labels), throwsA(Problem.permission));
      issue = 'cameraBusy';
      await expectLater(transport.scan(labels), throwsA(Problem.cameraBusy));
      issue = 'camera';
      await expectLater(transport.scan(labels), throwsA(Problem.camera));
      issue = null;
      expect(await transport.scan(labels), isNull);
    },
  );

  test('A Tailscale invitation goes to the original LAN address with LAN authorization outside the payload', () async {
    const remoteHost = '100.77.22.33';
    final remoteInvite = Invitation.parse('NBT1 $remoteHost $pin $nonce');
    final remoteToken = base64Url
        .encode(List.filled(32, 4))
        .replaceAll('=', '');
    var calls = 0;
    messenger.setMockStreamHandler(
      connection,
      MockStreamHandler.inline(
        onListen: (arguments, events) {
          calls++;
          expect(arguments, containsPair('operation', 'pair'));
          expect(arguments, containsPair('host', pairing.host));
          expect(arguments, containsPair('token', pairing.token));
          if (arguments case {'body': String body}) {
            expect(body, isNot(contains(token)));
            expect(jsonDecode(body), containsPair('tailscaleHost', remoteHost));
            expect(jsonDecode(body), containsPair('invite', nonce));
          } else {
            fail('Expected a JSON body');
          }
          events.success(
            utf8.encode(
              jsonEncode({
                'kind': 'grant',
                'protocol': 1,
                'botNames': 1,
                'token': remoteToken,
              }),
            ),
          );
        },
      ),
    );
    await expectLater(
      transport.pair(remoteInvite, '123456').first,
      throwsA(Problem.identity),
    );
    await expectLater(
      transport.pair(invite, '123456', local: pairing).first,
      throwsA(Problem.identity),
    );
    expect(calls, 0);
    expect(
      await transport.pair(remoteInvite, '123456', local: pairing).first,
      remoteToken,
    );
    expect(calls, 1);
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    test(
      'The transport sends the correct platform on $platform and keeps the grant out of request bodies',
      () async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final sent = <String>[];
        messenger.setMockStreamHandler(
          connection,
          MockStreamHandler.inline(
            onListen: (arguments, events) {
              if (arguments case {
                'operation': String action,
                'body': String body,
                'host': String host,
                'pin': String identity,
              }) {
                expect(host, invite.host);
                expect(identity, base64.encode(List.filled(32, 1)));
                expect(body, isNot(contains(token)));
                final json = jsonDecode(body);
                if (action == 'pair') {
                  expect(arguments, isNot(contains('token')));
                  expect(json, {
                    ...request,
                    'invite': nonce,
                    'phone': platform == TargetPlatform.android
                        ? 'Android'
                        : 'iPhone',
                    'code': '123456',
                  });
                } else {
                  expect(arguments, containsPair('token', token));
                  expect(json, request);
                }
                final response = switch (action) {
                  'pair' => {
                    'kind': 'grant',
                    'protocol': 1,
                    'botNames': 1,
                    'token': token,
                  },
                  'bots' => {
                    'kind': 'bots',
                    'protocol': 1,
                    'botNames': 1,
                    'seq': 0,
                    'bots': <Object>[],
                  },
                  'forget' => {'kind': 'removed'},
                  _ => fail('Unexpected operation'),
                };
                sent.add(action);
                events.success(utf8.encode(jsonEncode(response)));
              } else {
                fail('Malformed channel arguments');
              }
            },
          ),
        );
        expect(await transport.pair(invite, '123456').first, token);
        expect(await transport.watch(pairing).first, isA<Snapshot>());
        await transport.forget(pairing);
        expect(sent, ['pair', 'bots', 'forget']);
      },
    );
  }
  test('An action keeps its channel until the native end event so the next answer cannot consume it', () async {
    const actions = EventChannel('newbot/action');
    late MockStreamHandlerEventSink response;
    void prepare() => messenger.setMockStreamHandler(
      actions,
      MockStreamHandler.inline(
        onListen: (_, events) {
          response = events;
          events.success(utf8.encode('{"kind":"accepted","ref":"8"}'));
        },
      ),
    );
    addTearDown(() => messenger.setMockStreamHandler(actions, null));
    var completed = false;
    prepare();
    final first = transport
        .act(pairing, {'kind': 'ignore'})
        .whenComplete(() => completed = true);
    await Future<void>.delayed(Duration.zero);
    expect(completed, isFalse);
    response.endOfStream();
    expect(await first, isA<Accepted>());
    prepare();
    final second = transport.act(pairing, {'kind': 'restore'});
    await Future<void>.delayed(Duration.zero);
    response.endOfStream();
    expect(await second, isA<Accepted>());
  });
  test('An action preserves the rejection from the computer after the channel closes', () async {
    const actions = EventChannel('newbot/action');
    messenger.setMockStreamHandler(
      actions,
      MockStreamHandler.inline(
        onListen: (_, events) {
          events.success(utf8.encode('{"kind":"error","error":"denied"}'));
          events.endOfStream();
        },
      ),
    );
    addTearDown(() => messenger.setMockStreamHandler(actions, null));
    await expectLater(
      transport.act(pairing, {'kind': 'answer'}),
      throwsA(Problem.denied),
    );
  });
  test(
    'An empty response reports a lost receipt, including when unpairing',
    () async {
      const actions = EventChannel('newbot/action');
      final empty = MockStreamHandler.inline(
        onListen: (arguments, events) => events.endOfStream(),
      );
      messenger.setMockStreamHandler(actions, empty);
      addTearDown(() => messenger.setMockStreamHandler(actions, null));
      messenger.setMockStreamHandler(connection, empty);
      await expectLater(
        transport.act(pairing, {'kind': 'lookup'}),
        throwsA(Problem.offline),
      );
      await expectLater(transport.forget(pairing), throwsA(Problem.offline));
    },
  );
  test('Bad bytes, rejected credentials and failed identity checks never yield bot names', () async {
    final replies = [
      (MockStreamHandlerEventSink sink) =>
          sink.success(Uint8List.fromList([255])),
      (MockStreamHandlerEventSink sink) =>
          sink.success(utf8.encode('{"kind":"error","error":"revoked"}')),
      (MockStreamHandlerEventSink sink) => sink.error(code: 'identity'),
    ];
    messenger.setMockStreamHandler(
      connection,
      MockStreamHandler.inline(
        onListen: (_, events) => replies.removeAt(0)(events),
      ),
    );
    for (final expected in [
      Problem.invalid,
      Problem.revoked,
      Problem.identity,
    ]) {
      await expectLater(transport.watch(pairing).first, throwsA(expected));
    }
  });
}
