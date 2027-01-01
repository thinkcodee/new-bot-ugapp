import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/handoff/handoff_page.dart';
import 'package:new_bot_mobile/handoff/handoffs.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/phone_home.dart';
import 'package:new_bot_mobile/pairing/phone_transport.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';
import 'package:new_bot_mobile/settings/device_settings.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

import 'computer_link_test.dart' show TestTransport, invite, token;
import 'session_test.dart' show update;

String key(int value) =>
    base64Url.encode(List.filled(32, value)).replaceAll('=', '');

const host = '100.84.15.17';
final remoteText = 'NBT1 $host ${invite.pin} ${invite.nonce}';
final remote = Invitation.parse(remoteText);
final local = Pairing(invite.host, invite.pin, token);
final tunnel = Pairing(host, invite.pin, key(2));
final both = local.withTailscale(tunnel);

class RoutedTransport extends TestTransport {
  final subscribed = <Pairing>[];
  final requests = <Pairing?>[];
  final sent = <Pairing>[];

  @override
  Future<String?> scan(ScanLabels labels) async => remoteText;

  @override
  Stream<String> pair(Invitation invite, String code, {Pairing? local}) {
    requests.add(local);
    if (error case final issue?) return Stream.error(issue);
    return pending?.stream ?? Stream.value(tunnel.token);
  }

  @override
  Stream<Frame> watch(Pairing pairing, {void Function()? onBatch}) {
    subscribed.add(pairing);
    return super.watch(pairing, onBatch: onBatch);
  }

  @override
  Future<Frame> act(Pairing pairing, Map<String, Object> action) {
    sent.add(pairing);
    if (action case {'kind': 'lookup', 'operation': String operation}) {
      actions.add(action);
      return Future.value(
        Receipt(operation, (
          id: 'task',
          title: 'Remote',
          status: 'running',
          step: 1,
          stopping: false,
          result: null,
        )),
      );
    }
    return super.act(pairing, action);
  }
}

void main() {
  test(
    'An existing v1 slot accepts one distinct remote grant for the same Mac',
    () {
      expect(Pairing.decode(local.encode()).tailscale, isNull);
      final restored = Pairing.decode(both.encode());
      expect(restored.host, invite.host);
      expect(restored.token, local.token);
      expect(restored.tailscale?.pin, invite.pin);
      expect(restored.tailscale?.token, tunnel.token);
      expect(restored.tailscale?.host, host);
      for (final invalid in [
        Pairing(host, key(5), tunnel.token),
        Pairing(host, invite.pin, token),
        Pairing(invite.host, invite.pin, tunnel.token),
        Pairing(host, invite.pin, 'invalid'),
      ]) {
        expect(() => local.withTailscale(invalid), throwsFormatException);
      }
      expect(
        () => Pairing.decode(both.encode().replaceFirst(host, '8.8.8.8')),
        throwsFormatException,
      );
    },
  );

  test('Grant renewal requires the original paired fingerprint and retains LAN on denial', () async {
    final transport = RoutedTransport();
    final link = ComputerLink(transport);
    addTearDown(link.dispose);
    expect(await link.pair(remote), Problem.identity);
    transport.saved = local;
    await link.restore();
    final device = link.computer;
    final wrong = Invitation.parse(remoteText.replaceFirst(invite.pin, key(3)));
    expect(await link.pair(wrong), Problem.identity);
    expect(transport.requests, isEmpty);
    transport.error = Problem.denied;
    expect(await link.pair(remote), Problem.denied);
    expect(transport.requests.single, local);
    expect(transport.saved, local);
    expect(transport.subscribed.last, local);
    transport.error = null;
    expect(await link.pair(remote), isNull);
    expect(link.computer, same(device));
    expect(link.hasTailscale, isTrue);
    expect(transport.saved?.encode(), both.encode());
    expect(transport.subscribed.last.host, local.host);
  });

  testWidgets(
    'The scanner matches a paired Mac by pin with four occupied slots',
    (tester) async {
      final slots = [
        for (var index = 0; index < 4; index++)
          RoutedTransport()
            ..saved = index == 2
                ? local
                : Pairing(invite.host, key(3 + index), key(10 + index)),
      ];
      final response = StreamController<String>(onCancel: () async {});
      slots[2].pending = response;
      await tester.pumpWidget(NewBot(home: PhoneHome(transports: slots)));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Connect a computer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scan QR code'));
      await tester.pumpAndSettle();
      expect(find.text(invite.pin), findsOneWidget);
      expect(find.text(host), findsOneWidget);
      expect(slots.expand((item) => item.requests), isEmpty);
      final confirm = find.text('Request Tailscale access');
      await tester.ensureVisible(confirm);
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(slots.expand((item) => item.requests), [local]);
      expect(find.textContaining(RegExp(r'^\d{6}$')), findsOneWidget);
      response.add(tunnel.token);
      await tester.pumpAndSettle();
      unawaited(response.close());
      await tester.pump();
      expect(response.hasListener, isFalse);
      expect(slots[2].saved?.tailscale?.token, tunnel.token);
      expect(
        slots.where((item) => item.saved?.tailscale != null),
        hasLength(1),
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'An unanswered LAN connection times out, then uses only remote credentials and permissions',
    (tester) async {
      final transport = RoutedTransport()..saved = both;
      final link = ComputerLink(transport);
      await link.restore();
      expect(transport.subscribed.single.host, local.host);
      await tester.pump(const Duration(seconds: 4));
      expect(transport.subscribed.last, tunnel);
      expect(transport.feeds.first.hasListener, isFalse);
      transport.feeds.last.add(update('remote', 'Remote'));
      await tester.pump();
      expect(link.computer?.viaTailscale, isTrue);
      expect(link.viaTailscale, isTrue);
      for (final action in [
        {'kind': 'handoff', 'botId': 'chief'},
        {'kind': 'inspect', 'section': 'history', 'botId': 'chief'},
        {'kind': 'send', 'botId': 'private'},
        {'kind': 'send', 'botId': 'chief', 'desktop': true},
      ]) {
        await expectLater(link.act(action), throwsA(Problem.denied));
      }
      await link.act({'kind': 'send', 'botId': 'chief'});
      expect(transport.sent.single, tunnel);
      link.dispose();
    },
  );

  test('Tailscale sends questions, replies and quotes through its own approved computer session', () async {
    final transport = RoutedTransport()..saved = both;
    final store = PhoneStore.open(':memory:');
    addTearDown(store.close);
    final link = ComputerLink(transport, store: store);
    addTearDown(link.dispose);
    await link.restore();
    link.reconnect(tailscale: true);
    final remoteSession = update('remote', 'Remote');
    remoteSession.session!.permissions.addAll(['execute', 'decide', 'core']);
    transport.feeds.last.add(remoteSession);
    await Future<void>.delayed(Duration.zero);
    final question = (seq: 1, at: 2, text: 'Ready?', answers: ['Yes', 'No']);
    await link.send('chief', question: question, answer: 'Yes');
    await link.send('chief', quote: 1, answer: 'Discuss');
    await expectLater(
      link.send('chief', question: question, answer: 'Wait', free: true),
      throwsA(Problem.denied),
    );
    await expectLater(
      link.send('chief', taskQuote: 't1', answer: 'Read'),
      throwsA(Problem.denied),
    );
    expect(transport.sent, hasLength(2));
    final more = update('remote', 'Remote', 1);
    more.session!.permissions.addAll(['execute', 'decide', 'core', 'history']);
    transport.feeds.last.add(more);
    await Future<void>.delayed(Duration.zero);
    await link.send('chief', question: question, answer: 'Wait', free: true);
    await link.send('chief', taskQuote: 't1', answer: 'Read');
    await link.send('chief', quote: 3, historical: true, answer: 'Earlier');
    expect(transport.sent, everyElement(tunnel));
    expect(transport.actions.map((action) => action['kind']), [
      'answer',
      'send',
      'answer',
      'send',
      'send',
    ]);
    expect(transport.actions, everyElement(containsPair('desktop', true)));
    expect(transport.actions, everyElement(isNot(contains('useDuty'))));
  });

  test('LAN outages fall back, while identity errors block both routes until repaired', () async {
    final transport = RoutedTransport()..saved = both;
    final link = ComputerLink(transport);
    addTearDown(link.dispose);
    await link.restore();
    transport.feeds.single.addError(Problem.offline);
    await Future<void>.delayed(Duration.zero);
    expect(transport.subscribed.last, tunnel);
    transport.feeds.last.addError(Problem.identity);
    await Future<void>.delayed(Duration.zero);
    link.reconnect();
    link.resume();
    expect(link.canReconnect, isFalse);
    expect(transport.subscribed, [both, tunnel]);
    expect(link.problem, Problem.identity);
  });

  test('A LAN certificate mismatch never triggers Tailscale', () async {
    final transport = RoutedTransport()..saved = both;
    final link = ComputerLink(transport);
    addTearDown(link.dispose);
    await link.restore();
    transport.feeds.single.addError(Problem.identity);
    await Future<void>.delayed(Duration.zero);
    link.reconnect(tailscale: true);
    expect(transport.subscribed, [both]);
    expect(link.problem, Problem.identity);
  });

  testWidgets(
    'An explicit Tailscale verification keeps both grants and checks the saved Mac',
    (tester) async {
      final transport = RoutedTransport()..saved = both;
      final link = ComputerLink(transport);
      addTearDown(link.dispose);
      await link.restore();
      transport.feeds.single.add(update('local', 'Home'));
      await tester.pump();
      transport.feeds.single.addError(Problem.identity);
      await tester.pumpWidget(NewBot(home: Connectors([link])));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Mac ·').first);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Could not verify this Mac on the local network'),
        findsOneWidget,
      );
      final verify = find.text('Reverify Tailscale connection');
      expect(verify, findsOneWidget);
      await tester.tap(verify);
      await tester.pump();
      expect(transport.subscribed, [both, tunnel]);
      expect(link.canReconnect, isFalse);
      expect(link.names, isEmpty);
      expect(transport.sent, isEmpty);
      transport.feeds.last.add(update('remote', 'Outside'));
      await tester.pumpAndSettle();
      expect(link.viaTailscale, isTrue);
      expect(link.computer!.thread(Bot.chief).history.single.text, 'Outside');
      expect(link.problem, isNull);
      expect(verify, findsNothing);
      expect(transport.saved, same(both));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Verification failures, cancellation and backgrounding keep automatic connections blocked',
    (tester) async {
      final transport = RoutedTransport()..saved = both;
      final link = ComputerLink(transport);
      await link.restore();
      link.reverifyTailscale();
      expect(transport.subscribed, [both]);
      transport.feeds.single.addError(Problem.identity);
      await tester.pump();
      for (final outcome in [
        'offline',
        'identity',
        'invalid',
        'closed',
        'cancel',
        'paused',
        'timeout',
      ]) {
        final before = transport.feeds.length;
        link.reverifyTailscale();
        link.reverifyTailscale();
        expect(link.verifyingTailscale, isTrue);
        expect(transport.subscribed.last, same(tunnel));
        final attempt = transport.feeds.last;
        switch (outcome) {
          case 'cancel':
            link.cancelVerification();
          case 'paused':
            link.pause();
            link.resume();
          case 'closed':
            unawaited(attempt.close());
          case 'timeout':
            await tester.pump(const Duration(seconds: 21));
          default:
            attempt.addError(Problem.values.byName(outcome));
        }
        await tester.pump();
        if (!attempt.isClosed) attempt.add(update('stale', 'Late reply'));
        link.reconnect();
        await tester.pump(const Duration(minutes: 1));
        expect(link.verifyingTailscale, isFalse, reason: outcome);
        expect(link.canReconnect, isFalse, reason: outcome);
        expect(link.problem, Problem.identity, reason: outcome);
        expect(transport.feeds.length, before + 1, reason: outcome);
        expect(link.names, isEmpty, reason: outcome);
      }
      link.dispose();
    },
  );

  testWidgets(
    'Reverification checks the known grant after restarting and rejects LAN grants',
    (tester) async {
      final store = PhoneStore.open(':memory:');
      addTearDown(store.close);
      final transport = RoutedTransport()..saved = both;
      final original = ComputerLink(transport, store: store);
      await original.restore();
      original.reconnect(tailscale: true);
      transport.feeds.last.add(update('remote', 'Private'));
      await tester.pump();
      original.dispose();
      final link = ComputerLink(transport, store: store);
      await link.restore();
      transport.feeds.last.add(update('local', 'Home'));
      await tester.pump();
      transport.feeds.last.addError(Problem.identity);
      await tester.pump();
      for (final grant in ['local', 'different']) {
        link.reverifyTailscale();
        transport.feeds.last.add(update(grant, 'Blocked'));
        await tester.pump();
        link.pause();
        link.resume();
        await tester.pump();
        expect(link.needsTailscaleCheck, isTrue);
        expect(link.failedOnTailscale, isTrue);
        expect(link.verifyingTailscale, isFalse);
        expect(link.canReconnect, isFalse);
        expect(link.names, isEmpty);
        expect(link.problem, Problem.identity);
        expect(store.option('tailscale/${invite.pin}'), 'remote');
      }
      link.reverifyTailscale();
      transport.feeds.last.add(update('remote', 'Allowed'));
      await tester.pump();
      expect(link.computer!.thread(Bot.chief).history.single.text, 'Allowed');
      link.dispose();
    },
  );

  testWidgets(
    'Remote revocation during a verification removes only the remote grant without a LAN retry',
    (tester) async {
      final transport = RoutedTransport()..saved = both;
      final link = ComputerLink(transport);
      await link.restore();
      transport.feeds.single.addError(Problem.identity);
      await tester.pump();
      link.reverifyTailscale();
      transport.feeds.last.addError(Problem.revoked);
      await tester.pump();
      await tester.pump(const Duration(minutes: 1));
      expect(transport.subscribed, [both, tunnel]);
      expect(link.hasTailscale, isFalse);
      expect(link.tailscaleRevoked, isTrue);
      expect(link.canReconnect, isFalse);
      expect(transport.saved?.encode(), local.encode());
      expect(await link.forget(), isFalse);
      link.dispose();
    },
  );

  test('Switching routes isolates drafts and remote revocation preserves the original grant', () async {
    final store = PhoneStore.open(':memory:');
    addTearDown(store.close);
    final transport = RoutedTransport()..saved = both;
    final link = ComputerLink(transport, store: store);
    addTearDown(link.dispose);
    await link.restore();
    transport.feeds.single.add(update('local', 'Home'));
    await Future<void>.delayed(Duration.zero);
    final thread = link.computer!.thread(Bot.chief);
    link.edit('chief', 'LAN draft');
    link.reconnect(tailscale: true);
    expect(thread.history, isEmpty);
    expect(thread.draft, isEmpty);
    transport.feeds.last.add(update('remote', 'Outside'));
    await Future<void>.delayed(Duration.zero);
    expect(thread.history.single.text, 'Outside');
    link.edit('chief', 'Private draft');
    transport.feeds.last.addError(Problem.revoked);
    await Future<void>.delayed(Duration.zero);
    expect(link.hasTailscale, isFalse);
    expect(link.tailscaleRevoked, isTrue);
    expect(transport.saved?.encode(), local.encode());
    expect(transport.subscribed.last.host, local.host);
    expect(store.remoteDraft('${invite.pin}/remote', 'chief'), isEmpty);
    transport.feeds.last.add(update('local', 'Back home'));
    await Future<void>.delayed(Duration.zero);
    expect(link.computer?.isOnline, isTrue);
    expect(link.viaTailscale, isFalse);
    expect(thread.draft, 'LAN draft');
    expect(thread.history.single.text, 'Back home');
  });

  test('A reused LAN grant ID cannot publish a Tailscale snapshot', () async {
    final transport = RoutedTransport()..saved = both;
    final link = ComputerLink(transport);
    addTearDown(link.dispose);
    await link.restore();
    transport.feeds.single.add(update('shared', 'Home'));
    await Future<void>.delayed(Duration.zero);
    link.reconnect(tailscale: true);
    transport.feeds.last.add(update('shared', 'Forbidden'));
    await Future<void>.delayed(Duration.zero);
    expect(link.names, isEmpty);
    expect(link.problem, Problem.identity);
    expect(link.computer?.isOnline, isFalse);
  });

  test('A Tailscale snapshot without a grant is rejected', () async {
    final transport = RoutedTransport()..saved = both;
    final link = ComputerLink(transport);
    addTearDown(link.dispose);
    await link.restore();
    link.reconnect(tailscale: true);
    transport.feeds.last.add(Snapshot(0, {'chief': 'Forbidden'}));
    await Future<void>.delayed(Duration.zero);
    expect(link.problem, Problem.invalid);
    expect(link.names, isEmpty);
    expect(link.session, isNull);
  });

  testWidgets(
    'A Tailscale handoff uses and follows only its own grant, including after restart',
    (tester) async {
      final store = PhoneStore.open(':memory:');
      addTearDown(store.close);
      final transport = RoutedTransport()..saved = both;
      final link = ComputerLink(transport, store: store);
      await link.restore();
      link.reconnect(tailscale: true);
      final outside = update('remote', 'Outside');
      outside.session!.permissions.addAll({'handoff', 'stopTask'});
      transport.feeds.last.add(outside);
      await tester.pump();
      final jobs = Handoffs(store.handoffs, [link]);
      final operation = operationId();
      await jobs.submit(operation, 'chief', jobs.targets.single, 'Remote task');
      final item = jobs.receipt(operation)!;
      expect(item.target.grant, 'remote');
      expect(item.task?.id, 'task');
      expect(transport.actions.map((a) => a['kind']), ['handoff', 'lookup']);
      expect(transport.sent, [tunnel, tunnel]);
      await tester.pumpWidget(NewBot(home: ReceiptPage(jobs, operation)));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('The computer accepted this task'),
        findsOneWidget,
      );
      expect(
        find.textContaining('This task was sent over the local network'),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
      jobs.dispose();
      link.dispose();

      final restored = ComputerLink(transport, store: store);
      await restored.restore();
      final home = update('local', 'Home');
      home.session!.permissions.addAll({'handoff', 'stopTask'});
      transport.feeds.last.add(home);
      await tester.pump();
      final follow = Handoffs(store.handoffs, [restored]);
      await tester.pumpWidget(NewBot(home: ReceiptPage(follow, operation)));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('This task was sent over Tailscale'),
        findsOneWidget,
      );
      expect(
        find.textContaining('original device or access has changed'),
        findsNothing,
      );
      await follow.refresh();
      await follow.stop(item);
      follow.follow(item, false);
      expect(follow.canDiscard(item), isFalse);
      expect(transport.actions, hasLength(2));
      follow.follow(item, true);
      restored.reconnect(tailscale: true);
      transport.feeds.last.add(outside);
      await tester.pump();
      await follow.stop(item);
      expect(transport.actions.map((a) => a['kind']), [
        'handoff',
        'lookup',
        'stopTask',
        'lookup',
      ]);
      expect(transport.sent, everyElement(tunnel));
      expect(restored.onOtherRoute('local'), isTrue);
      expect(restored.onOtherRoute('remote'), isFalse);
      expect(restored.onOtherRoute('expired-remote'), isFalse);
      await tester.pumpWidget(const SizedBox());
      follow.dispose();
      restored.dispose();
    },
  );

  for (final revoke in [true, false]) {
    test(
      'After a restart, ${revoke ? "revocation" : "renewal"} removes only the old Tailscale drafts and queue',
      () async {
        final store = PhoneStore.open(':memory:');
        addTearDown(store.close);
        final transport = RoutedTransport()..saved = both;
        final original = ComputerLink(transport, store: store);
        await original.restore();
        transport.feeds.single.add(update('local', 'Home'));
        await Future<void>.delayed(Duration.zero);
        original.edit('chief', 'LAN draft');
        original.reconnect(tailscale: true);
        transport.feeds.last.add(update('remote', 'Outside'));
        await Future<void>.delayed(Duration.zero);
        original.edit('chief', 'Private');
        final remoteIdentity = '${invite.pin}/remote';
        store.editRemote('$remoteIdentity/queued', 'chief', 'Later');
        store.operation(
          '$remoteIdentity/report',
          'chief',
          'report',
          'previous',
        );
        original.dispose();
        final restored = ComputerLink(transport, store: store);
        addTearDown(restored.dispose);
        await restored.restore();
        expect(store.remoteDraft(remoteIdentity, 'chief'), 'Private');
        if (revoke) {
          restored.reconnect(tailscale: true);
          transport.feeds.last.addError(Problem.revoked);
          await Future<void>.delayed(Duration.zero);
        } else {
          expect(await restored.pair(remote), isNull);
        }
        expect(store.remoteDraft(remoteIdentity, 'chief'), isEmpty);
        expect(store.remoteDraft('$remoteIdentity/queued', 'chief'), isEmpty);
        expect(store.option('read/$remoteIdentity/chief'), isNull);
        expect(
          store.operation('$remoteIdentity/report', 'chief', 'report', 'fresh'),
          'fresh',
        );
        expect(store.remoteDraft('${invite.pin}/local', 'chief'), 'LAN draft');
        expect(transport.saved?.token, local.token);
        expect(transport.saved?.tailscale != null, !revoke);
      },
    );
  }

  testWidgets(
    'A Tailscale session cannot discard a LAN receipt or report a lost grant',
    (tester) async {
      final store = PhoneStore.open(':memory:');
      addTearDown(store.close);
      final transport = RoutedTransport()..saved = both;
      final link = ComputerLink(transport, store: store);
      await link.restore();
      final session = update('local', 'Home');
      session.session!.permissions.add('handoff');
      transport.feeds.single.add(session);
      await tester.pump();
      final service = Handoffs(store.handoffs, [link]);
      final operation = operationId();
      expect(
        store.handoffs.insert(
          operation,
          'chief',
          service.targets.single,
          'LAN task',
        ),
        isTrue,
      );
      final item = service.receipt(operation)!;
      link.reconnect(tailscale: true);
      transport.feeds.last.add(update('remote', 'Outside'));
      await tester.pumpWidget(NewBot(home: ReceiptPage(service, operation)));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('This task was sent over the local network'),
        findsOneWidget,
      );
      expect(
        find.textContaining('original device or access has changed'),
        findsNothing,
      );
      expect(service.targets, isEmpty);
      service.follow(item, false);
      await tester.pump();
      expect(service.canDiscard(item), isFalse);
      expect(find.text('Delete local receipt'), findsNothing);
      service.discard(item);
      expect(service.receipt(operation), isNotNull);
      expect(transport.actions, isEmpty);
      await tester.pumpWidget(const SizedBox());
      service.dispose();
      link.dispose();
    },
  );
}
