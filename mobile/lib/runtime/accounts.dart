import 'dart:convert';
import 'dart:math';

import 'package:new_bot_mobile/runtime/online.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

enum Service {
  deepseek('DeepSeek', 'https://api.deepseek.com'),
  openai('OpenAI', 'https://api.openai.com/v1', Api.responses),
  anthropic('Anthropic', 'https://api.anthropic.com/v1', Api.messages),
  gemini('Gemini', 'https://generativelanguage.googleapis.com/v1beta/openai'),
  qwen('Qwen', 'https://dashscope.aliyuncs.com/compatible-mode/v1'),
  kimi('Kimi', 'https://api.moonshot.cn/v1'),
  glm('GLM', 'https://open.bigmodel.cn/api/paas/v4'),
  doubao('Doubao', 'https://ark.cn-beijing.volces.com/api/v3'),
  grok('Grok', 'https://api.x.ai/v1'),
  minimax('MiniMax', 'https://api.minimaxi.com/v1'),
  siliconflow('SiliconFlow', 'https://api.siliconflow.cn/v1'),
  openrouter('OpenRouter', 'https://openrouter.ai/api/v1'),
  custom('Custom', '');

  const Service(this.label, this.base, [this.api = Api.chat]);
  final String label, base;
  final Api api;
}

final class Choice {
  const Choice(this.account, this.model);
  const Choice.unset() : this('', '');
  final String account, model;
  bool get configured => account.isNotEmpty;
  List<String> encode() => [account, model];
  static Choice read(Object? value) => switch (value) {
    [String id, String model] => Choice(id, model),
    _ => throw const FormatException(),
  };
}

final class Account {
  Account(
    this.id,
    this.service,
    this.name,
    this.url,
    this.api,
    this.suffix,
    this.models,
  );
  final String id, name, url, suffix;
  final Service service;
  final Api api;
  final List<String> models;
  String get slot => 'account.$id';
  List<Object> encode() => [
    id,
    service.name,
    name,
    url,
    api.name,
    suffix,
    models,
  ];
  static Account read(Object? data) => switch (data) {
    [
      String id,
      String service,
      String name,
      String url,
      String api,
      String suffix,
      List<Object?> models,
    ] =>
      Account(
        id,
        Service.values.byName(service),
        name,
        url,
        Api.values.byName(api),
        suffix,
        models.cast<String>(),
      ),
    _ => throw const FormatException(),
  };
  Future<Online> open(String model) async {
    final raw = await Online.vault.read(key: slot);
    if (raw != null) {
      if (jsonDecode(raw) case [String address, String protocol, String key]
          when address == url &&
              protocol == api.name &&
              models.contains(model)) {
        return Online(address, model, key, api);
      }
    }
    throw const FormatException();
  }
}

/// Only non-secret account metadata and selections live in SQLite. A key is
/// usable solely with the exact endpoint and protocol it was tested against.
final class ModelBook {
  ModelBook(this.store, this.changed) {
    final raw = store.option('models');
    if (raw == null) return;
    if (jsonDecode(raw) case {
      'accounts': List<Object?> rows,
      'selections': Map<String, Object?> map,
      'search': bool search,
    }) {
      _accounts = rows.map(Account.read).toList();
      _choices = map.map((k, v) => MapEntry(k, Choice.read(v)));
      _search = search;
    } else {
      throw const FormatException();
    }
  }
  final PhoneStore store;
  final void Function() changed;
  List<Account> _accounts = [];
  Map<String, Choice> _choices = {};
  bool _search = false;
  List<Account> get accounts => List.unmodifiable(_accounts);
  Account? get deepseek => _accounts
      .where(
        (a) =>
            a.service == Service.deepseek &&
            a.url == endpoint(Service.deepseek.base, Api.chat),
      )
      .firstOrNull;
  bool get search => _search && deepseek != null;
  Choice? choice(String? bot) => _choices[bot ?? ''];
  Choice get main => choice(null) ?? const Choice.unset();
  String? legacy(String id) {
    final value = store.option('online/$id');
    return value == null || value.isEmpty ? null : value;
  }

  Account account(Choice choice) =>
      _accounts.singleWhere((a) => a.id == choice.account);
  String? recipient(String id) {
    final direct = legacy(id);
    if (direct != null) return direct;
    final current = choice(id) ?? main;
    return !current.configured
        ? null
        : '${current.model} · ${account(current).url}';
  }

  Future<Online> provider(String id) async {
    final direct = legacy(id);
    if (direct != null) return Online.load(id, direct);
    final current = choice(id) ?? main;
    if (!current.configured) throw const FormatException();
    return account(current).open(current.model);
  }

  void _commit(
    List<Account> accounts,
    Map<String, Choice> choices,
    bool search, {
    void Function(String)? save,
  }) {
    final encoded = jsonEncode({
      'accounts': accounts.map((item) => item.encode()).toList(),
      'selections': choices.map((key, value) => MapEntry(key, value.encode())),
      'search': search,
    });
    if (save == null) {
      store.setOption('models', encoded);
    } else {
      save(encoded);
    }
    _accounts = accounts;
    _choices = choices;
    _search = search;
    changed();
  }

  void setSearch(bool enabled) {
    if (enabled && deepseek == null) throw const FormatException();
    _commit(_accounts, _choices, enabled);
  }

  Set<String> get _retired {
    final raw = store.option('retiredKeys');
    if (raw == null || raw == '[]') return {};
    final stored = jsonDecode(raw);
    if (stored is! List<Object?>) throw const FormatException();
    final active = _accounts.map((account) => account.slot).toSet();
    return stored.whereType<String>().where((slot) {
      if (slot.startsWith('account.')) return !active.contains(slot);
      if (slot.startsWith('provider.')) {
        return legacy(slot.substring('provider.'.length)) == null;
      }
      return false;
    }).toSet();
  }

  bool get hasRetiredKeys => _retired.isNotEmpty;

  // Store only slot names, atomically with the change that stops using them.
  void _retire(String encoded, String slot, {String? legacyBot}) {
    store.setOptions({
      'models': encoded,
      if (legacyBot != null) 'online/$legacyBot': '',
      'retiredKeys': jsonEncode({..._retired, slot}.toList()),
    });
  }

  Future<void> retryKeyRemoval() async {
    final removed = <String>{};
    try {
      for (final slot in _retired) {
        try {
          await Online.vault.delete(key: slot);
          removed.add(slot);
        } on Exception {
          // Leave the slot queued until the device is unlocked.
        }
      }
      if (removed.isEmpty) return;
      store.setOption(
        'retiredKeys',
        jsonEncode(_retired.difference(removed).toList()),
      );
      changed();
    } on Exception {
      // A failed queue update leaves the saved configuration and retry intact.
    }
  }

  void select(String? bot, Choice? value, {void Function(String)? save}) {
    if (bot != null && legacy(bot) != null) throw const FormatException();
    if (value != null &&
        value.configured &&
        !_accounts.any(
          (entry) =>
              entry.id == value.account && entry.models.contains(value.model),
        )) {
      throw const FormatException();
    }
    final choices = {..._choices}..remove(bot ?? '');
    if (value != null) choices[bot ?? ''] = value;
    _commit(_accounts, choices, _search, save: save);
  }

  Future<void> removeLegacy(String bot) async {
    if (legacy(bot) == null) return;
    _commit(
      _accounts,
      {..._choices, bot: const Choice.unset()},
      _search,
      save: (encoded) => _retire(encoded, 'provider.$bot', legacyBot: bot),
    );
    await retryKeyRemoval();
  }

  Future<void> add(
    Service service,
    String name,
    String base,
    Api api,
    String key,
    List<String> models,
    String selected, {
    required bool main,
    Account? replacing,
  }) async {
    final url = endpoint(base, api);
    if (name.trim().isEmpty ||
        key.trim().isEmpty ||
        selected.trim().isEmpty ||
        !models.contains(selected) ||
        models.any((id) => id.isEmpty || id.length > 200) ||
        (key.length >= 6 &&
            [url, name, ...models].any((field) => field.contains(key))) ||
        (service != Service.custom &&
            (url != endpoint(service.base, service.api) ||
                api != service.api ||
                _accounts.any(
                  (a) => a.service == service && a != replacing,
                )))) {
      throw const FormatException();
    }
    final random = Random.secure();
    final id = base64Url.encode(List.generate(18, (_) => random.nextInt(256)));
    final account = Account(
      id,
      service,
      name,
      url,
      api,
      key.length > 8 ? key.substring(key.length - 4) : '',
      List.unmodifiable(models),
    );
    await Online.vault.write(
      key: account.slot,
      value: jsonEncode([url, api.name, key]),
    );
    try {
      final next = [..._accounts];
      final choices = {..._choices};
      if (replacing != null) {
        next[next.indexOf(replacing)] = account;
        choices.updateAll(
          (_, choice) => choice.account == replacing.id
              ? Choice(
                  id,
                  models.contains(choice.model) ? choice.model : selected,
                )
              : choice,
        );
      } else {
        next.add(account);
      }
      if (main) choices[''] = Choice(id, selected);
      _commit(
        next,
        choices,
        _search,
        save: replacing == null
            ? null
            : (encoded) => _retire(encoded, replacing.slot),
      );
    } catch (_) {
      await Online.vault.delete(key: account.slot);
      rethrow;
    }
    if (replacing != null) await retryKeyRemoval();
  }

  Future<void> disconnect(Account account) async {
    final choices = {..._choices};
    choices.updateAll(
      (_, value) => value.account == account.id ? const Choice.unset() : value,
    );
    _commit(
      [..._accounts]..remove(account),
      choices,
      account == deepseek ? false : _search,
      save: (encoded) => _retire(encoded, account.slot),
    );
    await retryKeyRemoval();
  }
}
