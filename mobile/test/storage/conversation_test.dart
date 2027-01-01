import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

void main() {
  test('Deep searches yield between windows and return only snippets from the current bots', () async {
    final store = PhoneStore.open(':memory:');
    addTearDown(store.close);
    final message = '${'x' * 3000}Search for 100%_';
    store.finish('chief', message, 'Before');
    for (var i = 0; i < 330; i++) {
      store.finish('chief', 'Skip $i', 'After');
    }
    var chunks = 0;
    final empty = await store.matchPage(['chief'], '100%_', () => ++chunks > 1);
    expect(empty, isEmpty);
    final page = await store.matchPage(['chief'], '100%_', () => false);
    expect(page.single.text, contains('100%_'));
    expect(page.single.text.length, lessThanOrEqualTo(132));
    for (var i = 0; i < 30; i++) {
      store.rememberSearch('query $i');
    }
    expect(store.searches, hasLength(8));
    expect(store.searches.last, 'query 22');
  });
  test('A removed message cannot be replaced by another message with the same link or notification', () {
    final store = PhoneStore.open(':memory:');
    addTearDown(store.close);
    store.finish('chief', 'Test', 'Result', task: true);
    final seq = store.recentTasks().single.seq;
    const target = (pin: 'test', grant: 'one', bot: 'other', label: 'Label');
    expect(
      store.handoffs.insert('1', 'chief', target, 'Result', anchor: seq),
      isTrue,
    );
    store.removeMessages('chief', {seq, seq - 1});
    store.finish('chief', 'Other', 'Next', task: true);
    expect(store.recentTasks().single.seq, greaterThan(seq));
    expect(store.around('chief', seq), isEmpty);
    expect(store.handoffs.receipt('1')?.anchor, isNull);
    expect(store.handoffs.receipt('1')?.text, 'Result');
  });
  test(
    'Persist only approved excerpts and keep old receipts accessible in pages',
    () {
      final store = PhoneStore.open(':memory:');
      addTearDown(store.close);
      const target = (pin: 'test', grant: 'one', bot: 'other', label: 'Label');
      expect(
        store.handoffs.insert(
          'unapproved',
          'chief',
          target,
          'Body',
          selected: {'a': 'Unknown'},
        ),
        isFalse,
      );
      for (var i = 0; i < 98; i++) {
        expect(
          store.handoffs.insert(
            'r$i',
            'chief',
            target,
            'Body $i',
            selected: {'a': 'Body'},
          ),
          isTrue,
        );
      }
      final receipts = store.handoffs;
      expect(receipts.recent(), hasLength(40));
      expect(receipts.forBot('chief', offset: 80), hasLength(18));
      expect(receipts.forBot('chief', offset: 80).last.operation, 'r0');
      expect(receipts.excerpts('r0'), {'a': 'Body'});
      expect(receipts.excerpts('unapproved'), isEmpty);
      receipts.save('r0', (
        id: 't',
        title: 'Title',
        status: 'done',
        stopping: false,
        step: 2,
        result: 'Completed',
      ));
      expect(receipts.updated('r0'), isNotNull);
      expect(receipts.tracks('test', 'one', 'other', 't'), isTrue);
      expect(receipts.tracks('test', 'different', 'other', 't'), isFalse);
    },
  );
  test('Search pages are bounded and the focused context excludes removed messages and other bots', () {
    final store = PhoneStore.open(':memory:');
    addTearDown(store.close);
    for (var i = 0; i < 160; i++) {
      store.finish('chief', 'weekly report $i', 'OK');
      store.finish('secretary', 'weekly report private', 'private');
    }
    final first = store.searchMessages(['chief'], 'WEEKLY');
    expect(first, hasLength(30));
    final next = store.searchMessages(
      ['chief'],
      'weekly',
      before: first.last.seq,
    );
    expect({...first, ...next}, hasLength(60));
    expect(
      [...first, ...next].any((entry) => entry.text.contains('private')),
      isFalse,
    );
    final seq = next.last.seq;
    store.removeMessages('chief', {seq + 1});
    final rows = store.around('chief', seq);
    expect(rows.length, lessThanOrEqualTo(33));
    expect(rows.any((row) => row.sequence == seq), isTrue);
    expect(
      rows.any(
        (row) => row.sequence == seq + 1 || row.text.contains('private'),
      ),
      isFalse,
    );
    store.removeMessages('chief', {seq});
    expect(store.around('chief', seq), isEmpty);
  });
  test('A paused receipt survives reopening, stays out of refresh, then resumes the same operation', () {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = '${dir.path}/phone.db';
    var store = PhoneStore.open(file);
    store.setOption('welcome', 'seen');
    store.finish('chief', 'review', 'ok');
    final anchor = store.history('chief').first.sequence;
    const target = (pin: 'one', grant: 'phone', bot: 'chief', label: 'Desk');
    expect(
      store.handoffs.insert(
        'receipt',
        'chief',
        target,
        'intent',
        anchor: anchor,
      ),
      isTrue,
    );
    store.handoffs.follow('receipt', false);
    store.close();
    store = PhoneStore.open(file);
    addTearDown(store.close);
    expect(store.option('welcome'), 'seen');
    expect(store.handoffs.pending(), isEmpty);
    expect(store.handoffs.receipt('receipt')?.anchor, anchor);
    expect(
      store.handoffs.atMessage('chief', anchor).single.operation,
      'receipt',
    );
    expect(store.handoffs.atMessage('secretary', anchor), isEmpty);
    store.handoffs.follow('receipt', true);
    expect(store.handoffs.pending().single.operation, 'receipt');
  });
}
