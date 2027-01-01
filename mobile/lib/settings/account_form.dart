import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/runtime/accounts.dart';
import 'package:new_bot_mobile/runtime/online.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/settings/fields.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/settings/service_widgets.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

class AccountForm extends StatefulWidget {
  const AccountForm(this.runtime, this.service, {super.key, this.editing});
  final PhoneRuntime runtime;
  final Service service;
  final Account? editing;
  @override
  State<AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends State<AccountForm> {
  late final name = TextEditingController(text: widget.editing?.name);
  final secret = TextEditingController();
  late final address = TextEditingController(
    text: widget.editing?.url ?? widget.service.base,
  );
  late final model = TextEditingController(text: widget.editing?.models.first);
  late Api api = widget.editing?.api ?? widget.service.api;
  late List<String> models = widget.editing?.models ?? [];
  bool main = false;
  bool busy = false;
  bool saving = false;
  String? error;
  Online? request;
  @override
  void dispose() {
    for (final input in [name, secret, address, model]) {
      input.dispose();
    }
    request?.cancel();
    super.dispose();
  }

  void reset() {
    models = [];
    secret.clear();
    model.clear();
    setState(() => error = null);
  }

  Future<void> _run({required bool save}) async {
    final s = Strings.of(context);
    FocusScope.of(context).unfocus();
    final service = widget.service;
    final label = service == Service.custom
        ? name.text.trim()
        : serviceName(service, s);
    final key = secret.text.trim();
    final id = model.text.trim();
    final String url;
    try {
      url = endpoint(address.text.trim(), api);
    } on FormatException {
      setState(() => error = s.invalidBase);
      return;
    }
    if (key.isEmpty ||
        save && label.isEmpty ||
        key.length >= 6 && [url, id, label].any((text) => text.contains(key))) {
      setState(() => error = s.keyRequired);
      return;
    }
    if (save && id.isEmpty) {
      setState(() => error = s.chooseId);
      return;
    }
    final title = save
        ? (widget.editing == null ? s.verifyAdd : s.verifySave)
        : s.readModels;
    final detail = [
      if (save) id,
      url,
      api.label,
      '',
      save ? s.testHint : s.fetchDisclosure,
      if (save && (main || widget.editing != null)) s.cloudConsent,
    ].join('\n');
    if (!await confirm(context, title, detail) || !mounted) return;
    final provider = request = Online(url, id, key, api);
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (!save) {
        final entries = await provider.models();
        if (!mounted) return;
        models = entries;
        final selected = await page<String>(context, ModelList(models));
        if (mounted && selected != null) model.text = selected;
        return;
      }
      await provider.test();
      if (!mounted) return;
      setState(() => saving = true);
      await widget.runtime.models.add(
        service,
        label,
        url,
        api,
        key,
        {id, ...models}.toList(),
        id,
        main: main,
        replacing: widget.editing,
      );
      if (mounted) await showKeyRemovalNotice(context, widget.runtime.models);
      if (mounted) Navigator.pop(context, true);
    } on Object {
      if (mounted) {
        setState(
          () => error = saving
              ? s.localError
              : save
              ? s.cloudError
              : s.modelListFailed,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final service = widget.service;
    final custom = service == Service.custom;
    final editing = widget.editing != null;
    return PopScope(
      canPop: !saving,
      child: AbsorbPointer(
        absorbing: busy,
        child: DetailPage(editing ? s.editAccount : s.addAccount, [
          Center(child: ServiceMark(service, size: 42)),
          const SizedBox(height: 8),
          Center(child: Text(serviceName(service, s), style: Font.name)),
          const SizedBox(height: 20),
          if (custom)
            Section([
              Field(s.accountName, name, placeholder: s.customApi, limit: 40),
              Field(
                s.serviceUrl,
                address,
                placeholder: 'https://example.com/v1',
                keyboard: TextInputType.url,
                lines: 3,
                limit: 1000,
                onChange: (_) => reset(),
              ),
              Entry(
                s.apiProtocol,
                hint: api.label,
                open: () async {
                  final selected = await choose(
                    context,
                    Api.values.map((a) => a.label),
                    title: s.apiProtocol,
                  );
                  if (selected == null || !mounted || selected == api.label) {
                    return;
                  }
                  api = Api.values.firstWhere((a) => a.label == selected);
                  reset();
                },
              ),
            ])
          else
            Caption('${service.base} · ${api.label}'),
          Section([
            Field(
              'API Key',
              secret,
              placeholder: s.keyPrompt,
              secret: true,
              limit: 4096,
              onChange: (_) {
                if (error != null) setState(() => error = null);
              },
            ),
            Entry(
              s.readModels,
              icon: CupertinoIcons.arrow_down_circle,
              open: () => _run(save: false),
            ),
          ]),
          Caption(editing ? s.secretChange : s.keyNote),
          Section([
            Field('Model ID', model, placeholder: s.manualId, lines: 2),
            if (models.isNotEmpty)
              Entry(
                s.enableModel,
                hint: s.modelCount(models.length),
                open: () async {
                  final selected = await page<String>(
                    context,
                    ModelList(models),
                  );
                  if (mounted && selected != null) model.text = selected;
                },
              ),
            Entry(
              s.setMain,
              trailing: CupertinoSwitch(
                value: main,
                onChanged: (value) => setState(() => main = value),
              ),
            ),
          ]),
          if (error case final text?)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                text,
                style: Font.preview.copyWith(color: CupertinoColors.systemRed),
              ),
            ),
          CupertinoButton.filled(
            onPressed: busy ? null : () => _run(save: true),
            child: Text(
              busy
                  ? s.connecting
                  : editing
                  ? s.verifySave
                  : s.verifyAdd,
            ),
          ),
        ]),
      ),
    );
  }
}
