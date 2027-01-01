import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

void main() {
  for (final (count, size) in [(1001, 1), (6, 450000)]) {
    test(
      'All $count materials fit in importable files and retain their order',
      () {
        final store = PhoneStore.open(':memory:');
        addTearDown(store.close);
        for (var index = 0; index < count; index++) {
          store.keep(
            'chief',
            '${'中' * size}$index',
            kind: index.isEven ? 'note' : 'flow',
          );
        }
        final parts = store.exportNotes('chief').toList();
        expect(parts, hasLength(2));
        for (final part in parts) {
          expect(utf8.encode(part).length, lessThanOrEqualTo(8000000));
          store.restoreNotes('secretary', store.previewNotes(part));
        }
        final copies = store.notes('secretary').reversed.toList();
        expect(copies, hasLength(count));
        for (final (index, note) in copies.indexed) {
          expect(note.body.endsWith('$index'), isTrue);
          expect(note.kind, index.isEven ? 'note' : 'flow');
        }
      },
    );
  }

  test('Local material survives without a model, is searchable and scoped', () {
    final store = PhoneStore.open(':memory:');
    addTearDown(store.close);
    store.draft('chief', 'keep');
    for (final text in ['one', 'two', 'three']) {
      store.keep('chief', text);
    }
    store.keep('secretary', 'two private');
    expect(store.notes('chief', query: 'two').single.body, 'two');
    expect(store.bots.first.draft, 'keep');
    final copy = store.exportNotes('chief').single;
    expect(copy, isNot(contains('private')));
    expect(copy, isNot(contains('keep')));
    store.restoreNotes('secretary', store.previewNotes(copy));
    expect(store.notes('secretary').length, 4);
    expect(
      () => store.previewNotes('[{"kind":"system","body":"bad"}]'),
      throwsFormatException,
    );
    store.removeNote('chief', store.notes('secretary').first.id);
    expect(store.notes('secretary').length, 4);
  });
  test(
    'A handoff stays beside the selected original even if newer messages exist',
    () {
      final store = PhoneStore.open(':memory:');
      addTearDown(store.close);
      store.finish('chief', 'first', 'reply');
      final selected = store.history('chief').first.sequence;
      store.finish('chief', 'last', 'reply');
      const target = (
        bot: 'chief',
        pin: 'office',
        grant: 'phone',
        label: 'Desk',
      );
      expect(
        store.handoffs.insert(
          'test',
          'chief',
          target,
          'first',
          anchor: selected,
        ),
        isTrue,
      );
      expect(store.handoffs.forBot('chief').single.anchor, selected);
      expect(
        store.handoffs.insert(
          'foreign',
          'secretary',
          target,
          'first',
          anchor: selected,
        ),
        isFalse,
      );
    },
  );
  test('Pages are ordered and never cross the bot or duplicate a boundary', () {
    final store = PhoneStore.open(':memory:');
    addTearDown(store.close);
    for (var i = 0; i < 80; i++) {
      store.finish('chief', 'q$i', 'a$i');
    }
    final recent = store.history('chief', limit: 20);
    expect(recent.last.text, 'a79');
    expect(
      store
          .history('chief', before: recent.first.sequence, limit: 20)
          .last
          .text,
      'a69',
    );
    expect(store.history('chief', query: 'q1').length, 11);
  });
}
