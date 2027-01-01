import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/runtime/accounts.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';

String serviceName(Service service, Strings s) => switch (service) {
  Service.qwen => s.qwen,
  Service.glm => s.glm,
  Service.doubao => s.doubao,
  Service.siliconflow => s.siliconflow,
  Service.custom => s.customApi,
  _ => service.label,
};

class ServiceMark extends StatelessWidget {
  const ServiceMark(this.service, {super.key, this.size = 27});
  final Service service;
  final double size;
  @override
  Widget build(BuildContext context) {
    final symbol = switch (service) {
      Service.siliconflow => CupertinoIcons.layers,
      Service.openrouter => CupertinoIcons.arrow_branch,
      Service.custom => CupertinoIcons.chevron_left_slash_chevron_right,
      _ => null,
    };
    return symbol != null
        ? Icon(symbol, size: size, color: Palette.accent.resolveFrom(context))
        : Image.asset(
            'assets/services/${service.name}.png',
            width: size,
            height: size,
            color: [Service.openai, Service.grok].contains(service)
                ? Palette.ink.resolveFrom(context)
                : null,
          );
  }
}

Future<void> showKeyRemovalNotice(BuildContext context, ModelBook book) async {
  if (book.hasRetiredKeys) {
    await notice(context, Strings.of(context).keyRemovalPending);
  }
}

String accountSummary(Account account, Strings s) => [
  s.modelCount(account.models.length),
  if (account.suffix.isNotEmpty) '•••• ${account.suffix}',
].join(' · ');

class ModelList extends StatefulWidget {
  const ModelList(this.models, {super.key});
  final List<String> models;
  @override
  State<ModelList> createState() => _ModelListState();
}

class _ModelListState extends State<ModelList> {
  String filter = '';
  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final rows = widget.models
        .where((id) => id.toLowerCase().contains(filter))
        .toList();
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(middle: Text(s.enableModel)),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: CupertinoSearchTextField(
                placeholder: s.modelFilter,
                onChanged: (v) =>
                    setState(() => filter = v.trim().toLowerCase()),
              ),
            ),
            if (rows.isEmpty) Caption(s.noMatch),
            Expanded(
              child: ListView.builder(
                itemCount: rows.length,
                itemBuilder: (context, i) =>
                    Entry(rows[i], open: () => Navigator.pop(context, rows[i])),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
