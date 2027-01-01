import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/chat/chrome.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/devices/device_menu.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';

import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

bool canReport(ComputerLink link) =>
    link.session?.recipient != null &&
    ['handoff', 'core', 'reports'].every(link.can);

Future<void> weekly(
  BuildContext context,
  ComputerLink link,
  String bot,
  String id,
) async {
  final strings = Strings.of(context);
  final grant = link.session?.grant;
  final generation = link.generation;
  final target = link.session?.recipient;
  bool valid() =>
      generation == link.generation &&
      link.session?.grant == grant &&
      link.session?.recipient == target &&
      link.names.containsKey(bot);
  final days = strings.weekdays.split(' ');
  final day = await choose(context, days, title: strings.weekly);
  if (day == null || !context.mounted || !valid()) return;
  var time = DateTime(2026, 1, 1, 17);
  final chosen = await showCupertinoModalPopup<bool>(
    context: context,
    builder: (context) => Container(
      height: 300,
      color: Palette.surface.resolveFrom(context),
      child: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.time,
                initialDateTime: time,
                use24hFormat: true,
                onDateTimeChanged: (value) => time = value,
              ),
            ),
            CupertinoButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(strings.reviewInput),
            ),
          ],
        ),
      ),
    ),
  );
  if (chosen != true || !context.mounted || !valid()) return;
  try {
    final request = {
      'kind': 'weekly',
      'botId': bot,
      'taskId': id,
      'day': days.indexOf(day),
      'hour': time.hour,
      'minute': time.minute,
    };
    final preview = await link.act(request);
    if (preview is! PanelPage || !context.mounted || !valid()) return;
    final schedule = preview.items.first;
    final times = schedule.body
        .split('\n')
        .map(
          (value) =>
              DateTime.parse(value)
                  .toUtc()
                  .add(const Duration(hours: 8))
                  .toString()
                  .substring(0, 16),
        );
    if (!await confirm(
          context,
          strings.weekly,
          [
            strings.repeatNotice,
            '${link.computer?.label(strings)} · $target',
            ...times,
            preview.items.last.body,
          ].join('\n\n'),
          guard: link,
          valid: valid,
        ) ||
        !valid()) {
      return;
    }
    if (await link.act({...request, 'version': schedule.id}) is! Accepted) {
      throw Problem.invalid;
    }
    if (context.mounted) await notice(context, strings.remoteDone);
  } on Object {
    if (context.mounted) await notice(context, strings.remoteFailure);
  }
}

Future<void> report(
  BuildContext context,
  ComputerLink link,
  Bot bot, {
  PanelItem? selected,
  String? origin,
}) async {
  final strings = Strings.of(context);
  if (!link.can('history')) {
    return notice(context, strings.reportHistoryRequired);
  }
  final grant = link.session?.grant;
  final generation = link.generation;
  final target = link.session?.recipient;
  bool valid() =>
      generation == link.generation &&
      link.session?.grant == grant &&
      link.session?.recipient == target &&
      canReport(link) &&
      link.can('history') &&
      link.names.containsKey(bot.id);
  try {
    final core = (await link.inspect(bot.id, 'core')).items;
    if (!context.mounted || !valid()) return;
    final flows = core.where((row) => row.kind == 'flow').toList();
    PanelItem? flow = flows.where((row) => row.id == selected?.id).firstOrNull;
    final files = <String, PanelItem>{
      if (selected != null && selected.kind == 'file' && link.can('materials'))
        selected.id: selected,
    };
    final chosen = files.keys.toSet();
    int? next = 0;
    Future<void> loadFiles(BuildContext context, StateSetter update) async {
      try {
        final result = await link.inspect(
          bot.id,
          'materials',
          before: next == 0 ? null : next,
        );
        if (!context.mounted || !valid() || !link.can('materials')) return;
        update(() {
          for (final row in result.items) {
            if (row.kind == 'file') files[row.id] = row;
          }
          next = result.next;
        });
      } on Exception {
        if (context.mounted) await notice(context, strings.remoteFailure);
      }
    }

    if (selected != null && flow == null && chosen.isEmpty) {
      throw Problem.invalid;
    }
    final draft = link.computer!
        .thread(origin == null ? bot : Bot(origin, ''))
        .draft;
    PanelItem? destination;
    String query = '';

    var input = draft;
    final confirmed = await page<bool>(
      context,
      CupertinoPageScaffold(
        navigationBar: CupertinoNavigationBar(middle: Text(strings.report)),
        child: SafeArea(
          child: ListenableBuilder(
            listenable: link,
            builder: (context, child) => !valid()
                ? Center(child: Text(strings.offline))
                : StatefulBuilder(
                    builder: (context, update) => ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Text(
                          '${link.computer?.label(strings)} · ${origin == null ? '' : '${link.names[origin]} → '}${bot.name}\n$target',
                          style: Font.name,
                        ),
                        const SizedBox(height: 10),
                        Text(strings.reportHelp, style: Font.preview),
                        const SizedBox(height: 12),
                        CupertinoTextFormFieldRow(
                          decoration: fieldSurface(context),
                          initialValue: draft,
                          onChanged: (value) => input = value,
                          maxLength: 2000,
                          minLines: 1,
                          maxLines: 7,
                          placeholder: strings.draft,
                          padding: const EdgeInsets.all(12),
                        ),
                        const SizedBox(height: 18),
                        if (link.can('web')) ...[
                          RowEntry(
                            strings.webSearch,
                            subtitle: destination?.title,
                            open: () async {
                              if (destination != null) {
                                update(() {
                                  destination = null;
                                  query = '';
                                });
                                return;
                              }
                              try {
                                final result = await link.inspect(
                                  bot.id,
                                  'web',
                                );
                                if (context.mounted && valid()) {
                                  update(
                                    () => destination = result.items.single,
                                  );
                                }
                              } on Exception {
                                if (context.mounted) {
                                  await notice(context, strings.remoteFailure);
                                }
                              }
                            },
                          ),
                          if (destination != null) ...[
                            Text(strings.searchDisclosure, style: Font.preview),
                            CupertinoTextField(
                              decoration: fieldSurface(context),
                              maxLength: 200,
                              onChanged: (value) => query = value,
                              placeholder: strings.webSearch,
                            ),
                          ],
                        ],
                        Text(strings.flows, style: Font.name),
                        for (final row in flows)
                          RowEntry(
                            row.title,
                            subtitle: row.body,
                            trailing: Icon(
                              flow == row
                                  ? CupertinoIcons.checkmark_circle_fill
                                  : CupertinoIcons.circle,
                            ),
                            open: () =>
                                update(() => flow = flow == row ? null : row),
                          ),
                        if (link.can('materials')) ...[
                          Text(strings.materials, style: Font.name),
                          for (final row in files.values)
                            RowEntry(
                              row.title,
                              trailing: Icon(
                                chosen.contains(row.id)
                                    ? CupertinoIcons.checkmark_circle_fill
                                    : CupertinoIcons.circle,
                              ),
                              open: () => update(() {
                                if (!chosen.remove(row.id) &&
                                    chosen.length < 4) {
                                  chosen.add(row.id);
                                }
                              }),
                            ),
                          if (next != null)
                            CupertinoButton(
                              onPressed: link.acting
                                  ? null
                                  : () => loadFiles(context, update),
                              child: Text(
                                next == 0
                                    ? strings.pickFile
                                    : strings.loadEarlier,
                              ),
                            )
                          else if (files.isEmpty)
                            Text(strings.noItems, style: Font.preview),
                        ],
                        CupertinoButton.filled(
                          onPressed: link.acting
                              ? null
                              : () => Navigator.pop(context, true),
                          child: Text(strings.handoffSend),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
    if (!context.mounted || !valid() || confirmed != true) return;
    final text = input.trim();
    if (text.isEmpty) return await notice(context, strings.enterText);
    final request = {
      'kind': 'handoff',
      'botId': bot.id,
      'text': text,
      'origin': ?origin,
      'work': {
        if (destination != null && query.trim().isNotEmpty)
          'search': {'query': query.trim(), 'destination': destination!.id},
        'files': chosen.toList(),
        'flow': ?flow?.id,
      },
    };
    final identity = '${link.computer!.id}/$grant/report';
    final operation = link.store!.operation(
      identity,
      bot.id,
      jsonEncode(request),
      operationId(),
    );
    final result = await link.act({...request, 'operation': operation});
    if (result is! Accepted) throw Problem.invalid;
    link.store!.received(identity, bot.id, operation, null);
    if (context.mounted) {
      await notice(context, '${strings.reportPending}\n${result.ref}');
    }
  } on Object {
    if (context.mounted) await notice(context, strings.remoteFailure);
  }
}
