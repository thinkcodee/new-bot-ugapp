import 'dart:convert';

import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

enum Placement { pin, normal, archive }

final class Organization {
  Organization(this.store, this.changed);
  final PhoneStore store;
  final void Function() changed;

  Placement placement(String id) => switch (store.option('placement/$id')) {
    'archive' => Placement.archive,
    'pin' => Placement.pin,
    'normal' => Placement.normal,
    _ => id == 'chief' || id == 'secretary' ? Placement.pin : Placement.normal,
  };
  Map<String, String> get groups {
    final encoded = store.option('groups');
    if (encoded == null) return {};
    return (jsonDecode(encoded) as Map<String, Object?>).cast<String, String>();
  }

  String group(String id) => store.option('group/$id') ?? '';
  List<String> get order {
    final value = store.option('pinOrder');
    if (value == null) return ['chief', 'secretary'];
    return (jsonDecode(value) as List<Object?>).cast<String>();
  }

  List<Bot> pins(List<Bot> bots) {
    final pinned = {
      for (final b in bots)
        if (placement(b.id) == Placement.pin) b.id: b,
    };
    return [for (final id in order) ?pinned.remove(id), ...pinned.values];
  }

  void _apply(Map<String, String> changes) {
    store.setOptions(changes);
    changed();
  }

  void place(String id, Placement next) {
    final sequence = order..remove(id);
    if (next == Placement.pin) sequence.add(id);
    _apply({'placement/$id': next.name, 'pinOrder': jsonEncode(sequence)});
  }

  void sort(List<String> ids) {
    final remaining = order.where((id) => !ids.contains(id));
    _apply({
      'pinOrder': jsonEncode([...ids, ...remaining]),
    });
  }

  String saveGroup(String? id, String name) {
    final current = groups;
    final key = id ?? DateTime.now().microsecondsSinceEpoch.toString();
    if (name.trim().isEmpty ||
        name.length > 40 ||
        current.entries.any((e) => e.key != key && e.value == name)) {
      throw const FormatException();
    }
    current[key] = name;
    _apply({'groups': jsonEncode(current)});
    return key;
  }

  void move(String id, String groupId) {
    if (groupId.isNotEmpty && !groups.containsKey(groupId)) {
      throw const FormatException();
    }
    _apply({
      'group/$id': groupId,
      if (placement(id) == Placement.archive) 'placement/$id': 'normal',
    });
  }

  void deleteGroup(String groupId) {
    if (groupId.isEmpty) return;
    _apply({
      'groups': jsonEncode(groups..remove(groupId)),
      for (final bot in store.bots)
        if (group(bot.id) == groupId) 'group/${bot.id}': '',
    });
  }
}
