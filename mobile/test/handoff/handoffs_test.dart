import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/devices/bot_list.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/handoff/handoffs.dart';
import 'package:new_bot_mobile/handoff/handoff_page.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

import '../pairing/computer_link_test.dart' show TestTransport, invite;
import '../pairing/tailscale_test.dart' show RoutedTransport, both;
import '../pairing/session_test.dart' show update;

class Host extends TestTransport {
  bool missing = false;
  bool lost = true;
  bool finished = false;
  @override
  Future<Frame> act(Pairing pairing, Map<String, Object> action) async {
    actions.add(action);
    if (lost) throw Problem.offline;
    if (action['kind'] == 'lookup') {
      if (missing) return Receipt(action['operation'].toString(), null);
      return Receipt(action['operation'].toString(), (
        id: 'first',
        title: 'Draft',
        step: 1,
        stopping: false,
        status: finished ? 'done' : 'running',
        result: finished ? 'Complete' : null,
      ));
    }
    return Accepted('first');
  }
}

void main() {
  testWidgets(
    'Removing one bot from remote grant allows discarding its paused receipt',
    (tester) async {
      final store = PhoneStore.open(':memory:');
      addTearDown(store.close);
      final local = PhoneRuntime(store);
      addTearDown(local.dispose);
      final transport = RoutedTransport()..saved = both;
      final link = ComputerLink(transport, store: store);
      addTearDown(link.dispose);
      await link.restore();
      link.reconnect(tailscale: true);
      final session = update('remote', 'Outside');
      session.session!.permissions.add('handoff');
      session.bots['former'] = 'Former bot';
      session.session!.threads['former'] = session.session!.threads['chief']!;
      transport.feeds.last.add(session);
      await tester.pump();
      final jobs = Handoffs(store.handoffs, [link]);
      addTearDown(jobs.dispose);
      final operation = operationId();
      await jobs.submit(operation, 'secretary', jobs.targets.last, 'task');
      final item = jobs.receipt(operation)!;
      expect(item.target.bot, 'former');
      link.reconnect(tailscale: true);
      final reduced = update('remote', 'Outside');
      reduced.session!.permissions.add('handoff');
      transport.feeds.last.add(reduced);
      await tester.pump();
      jobs.follow(item, false);
      expect(link.names, {'chief': 'Main'});
      expect(jobs.linkFor(item), isNull);
      expect(local.dismiss('secretary'), isFalse);
      expect(jobs.canDiscard(item), isTrue);
      jobs.discard(item);
      expect(local.dismiss('secretary'), isTrue);
    },
  );

  testWidgets(
    'Missing receipts require a second confirmation with the same operation and unchanged text',
    (tester) async {
      final host = Host()
        ..lost = false
        ..missing = true
        ..finished = true;
      final store = PhoneStore.open(':memory:');
      addTearDown(store.close);
      final link = ComputerLink(host);
      addTearDown(link.dispose);
      await link.pair(invite);
      final snapshot = update('original', 'Main');
      snapshot.session!.permissions.add('handoff');
      host.feeds.single.add(snapshot);
      await tester.pump();
      final service = Handoffs(store.handoffs, [link]);
      addTearDown(service.dispose);
      final operation = operationId();
      await service.submit(
        operation,
        'chief',
        service.targets.single,
        'original text',
      );
      await service.refresh();
      expect(host.actions.map((item) => item['kind']), ['handoff', 'lookup']);
      await tester.pumpWidget(
        NewBot(
          home: ListenableBuilder(
            listenable: service,
            builder: (context, _) => HandoffCard(
              service: service,
              item: service.forBot('chief').single,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry with the same ID'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(host.actions, hasLength(2));
      host.missing = false;
      await tester.tap(find.text('Retry with the same ID'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry with the same ID').last);
      await tester.pumpAndSettle();
      expect(host.actions[2], host.actions.first);
      expect(host.actions.last['operation'], operation);
      expect(service.forBot('chief'), hasLength(1));
      expect(find.text('Complete'), findsOneWidget);
      await tester.tap(find.text('Start a new task'));
      await tester.pumpAndSettle();
      expect(find.textContaining('This creates another task'), findsOneWidget);
      expect(host.actions, hasLength(4));
    },
  );

  testWidgets(
    'Only edited preview text leaves the phone after selecting and confirming a target',
    (tester) async {
      final host = Host()
        ..lost = false
        ..finished = true;
      final store = PhoneStore.open(':memory:');
      addTearDown(store.close);
      final runtime = PhoneRuntime(store);
      addTearDown(runtime.dispose);
      final link = ComputerLink(host);
      addTearDown(link.dispose);
      await link.pair(invite);
      final snapshot = update('original', 'Main');
      snapshot.session!.permissions.add('handoff');
      host.feeds.single.add(snapshot);
      await tester.pump();
      final service = Handoffs(store.handoffs, [link]);
      addTearDown(service.dispose);
      await tester.pumpWidget(
        PhoneScope(
          runtime: runtime,
          child: NewBot(home: BotList(handoffs: service)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Main bot').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), 'Private draft');
      await tester.tap(find.bySemanticsLabel('More actions'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Send task to computer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send task to computer'));
      await tester.pumpAndSettle();
      expect(host.actions, isEmpty);
      await tester.tap(find.textContaining('Mac ·').last);
      await tester.enterText(find.byType(EditableText).last, 'Approved text');
      await tester.pumpAndSettle();
      expect(host.actions, isEmpty);
      await tester.ensureVisible(find.text('Review task'));
      await tester.tap(find.text('Review task'));
      await tester.pumpAndSettle();
      expect(host.actions, isEmpty);
      expect(find.textContaining('Approved text'), findsWidgets);
      await tester.tap(find.text('Confirm task').last);
      await tester.pumpAndSettle();
      expect(host.actions.first['text'], 'Approved text');
      expect(host.actions.first.toString(), isNot(contains('Private draft')));
      expect(find.text('Complete'), findsOneWidget);
      expect(store.bots.first.draft, 'Private draft');
    },
  );

  test('Double confirmation, lost receipts, restart, and a lost stop never create a second task', () async {
    final directory = Directory.systemTemp.createTempSync();
    addTearDown(() => directory.deleteSync(recursive: true));
    final path = '${directory.path}/db';
    final host = Host();
    final link = ComputerLink(host);
    addTearDown(link.dispose);
    await link.pair(invite);
    final data = update('initial', 'Main');
    data.session!.permissions.addAll(['handoff', 'stopTask']);
    host.feeds.single.add(data);
    await Future<void>.delayed(Duration.zero);
    var store = PhoneStore.open(path);
    var service = Handoffs(store.handoffs, [link]);
    final target = service.targets.single;
    final operation = operationId();
    await Future.wait([
      for (final _ in [1, 2])
        service.submit(operation, 'chief', target, 'only this'),
    ]);
    expect(
      host.actions.where((item) => item['kind'] == 'handoff'),
      hasLength(1),
    );
    expect(service.forBot('chief').single.task, isNull);
    expect(service.forBot('secretary'), isEmpty);
    service.dispose();
    store.close();
    host.lost = false;
    store = PhoneStore.open(path);
    addTearDown(store.close);
    service = Handoffs(store.handoffs, [link]);
    addTearDown(service.dispose);
    await service.refresh();
    final job = service.forBot('chief').single;
    expect(job.task?.status, 'running');
    host.lost = true;
    await service.stop(job);
    expect(service.forBot('chief').single.task?.status, 'running');
    host.lost = false;
    host.finished = true;
    await service.refresh();
    await service.refresh();
    expect(service.forBot('chief').single.task?.result, 'Complete');
    expect(
      host.actions.where((item) => item['kind'] == 'handoff'),
      hasLength(1),
    );
    expect(
      host.actions.where((item) => item['kind'] == 'stopTask'),
      hasLength(1),
    );
    expect(store.history('chief'), isEmpty);
  });
  test(
    'A new pairing cannot retrieve or resubmit a previous operation',
    () async {
      final store = PhoneStore.open(':memory:');
      addTearDown(store.close);
      final host = Host();
      final link = ComputerLink(host, store: store);
      addTearDown(link.dispose);
      final service = Handoffs(store.handoffs, [link]);
      addTearDown(service.dispose);
      for (final grant in ['first', 'next']) {
        await link.pair(invite);
        final data = update(grant, 'Main');
        data.session!.permissions.add('handoff');
        host.feeds.last.add(data);
        await Future<void>.delayed(Duration.zero);
        if (grant == 'first') {
          await service.submit(
            operationId(),
            'chief',
            service.targets.single,
            'input',
          );
          await link.forget();
        }
      }
      final before = host.actions.length;
      await service.refresh();
      final item = service.forBot('chief').single;
      expect(service.linkFor(item), isNull);
      await service.retry(item);
      expect(host.actions, hasLength(before));
    },
  );

  testWidgets(
    'Only a confirmed lost receipt is removed, with no action on the computer',
    (tester) async {
      final store = PhoneStore.open(':memory:');
      addTearDown(store.close);
      final local = PhoneRuntime(store);
      addTearDown(local.dispose);
      final host = Host()..lost = false;
      final link = ComputerLink(host, store: store);
      addTearDown(link.dispose);
      await link.pair(invite);
      final data = update('source', 'Main');
      data.session!.permissions.add('handoff');
      host.feeds.single.add(data);
      await tester.pump();
      final jobs = Handoffs(store.handoffs, [link]);
      addTearDown(jobs.dispose);
      final id = operationId();
      final target = jobs.targets.single;
      await jobs.submit(
        id,
        'secretary',
        target,
        'Review notes',
        selected: {'doc': 'notes'},
      );
      final item = jobs.receipt(id)!;
      jobs.follow(item, false);
      expect(jobs.canDiscard(item), isFalse);
      data.session!.permissions.remove('handoff');
      expect(jobs.canDiscard(item), isTrue);
      data.session!.permissions.add('handoff');
      jobs.discard(item);
      expect(jobs.receipt(id), isNotNull);
      store.handoffs.insert('keep', 'chief', target, 'Separate task');
      expect(local.dismiss('secretary'), isFalse);
      await tester.pumpWidget(NewBot(home: ReceiptPage(jobs, id)));
      await tester.pumpAndSettle();
      final remove = find.text('Delete local receipt');
      expect(remove, findsNothing);
      link.pause();
      await tester.pumpAndSettle();
      expect(remove, findsNothing);
      await link.forget();
      await tester.pumpAndSettle();
      final requests = host.actions.length;
      jobs.follow(item, true);
      await tester.pumpAndSettle();
      expect(remove, findsNothing);
      jobs.follow(item, false);
      await tester.pumpAndSettle();
      await tester.tap(remove);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(jobs.receipt(id), isNotNull);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      await tester.tap(remove.last);
      await tester.pumpAndSettle();
      expect(jobs.receipt(id), isNull);
      expect(jobs.follows(item), isFalse);
      expect(jobs.excerpts(id), isEmpty);
      expect(jobs.updated(id), isNull);
      expect(store.option('tracked/first/$id'), isNull);
      expect(store.option('paused/$id'), isNull);
      expect(jobs.receipt('keep'), isNotNull);
      expect(local.dismiss('secretary'), isTrue);
      expect(host.actions, hasLength(requests));
    },
  );

  test('Pausing issues no stop or retry and only lookup can resume the original receipt', () async {
    final store = PhoneStore.open(':memory:');
    addTearDown(store.close);
    final host = Host()..lost = false;
    final link = ComputerLink(host, store: store);
    addTearDown(link.dispose);
    await link.pair(invite);
    final data = update('tracking', 'Main');
    data.session!.permissions.addAll(['handoff', 'stopTask']);
    host.feeds.last.add(data);
    await Future<void>.delayed(Duration.zero);
    final jobs = Handoffs(store.handoffs, [link]);
    addTearDown(jobs.dispose);
    final id = operationId();
    await jobs.submit(
      id,
      'chief',
      jobs.targets.single,
      'Reviewed excerpt',
      selected: {'doc.txt': 'excerpt'},
    );
    final item = jobs.receipt(id)!;
    jobs.follow(item, false);
    host.finished = true;
    await jobs.refresh();
    await jobs.stop(item);
    await jobs.recheck(item);
    expect(host.actions.map((call) => call['kind']), ['handoff', 'lookup']);
    expect(jobs.receipt(id)?.task?.status, 'running');
    jobs.follow(item, true);
    await jobs.refresh();
    expect(host.actions.map((call) => call['kind']), [
      'handoff',
      'lookup',
      'lookup',
    ]);
    expect(jobs.receipt(id)?.task?.status, 'done');
    expect(jobs.excerpts(id), {'doc.txt': 'excerpt'});
  });
}
