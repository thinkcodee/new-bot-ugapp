import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/chat/materials.dart';
import 'package:new_bot_mobile/chat/reading.dart';
import 'package:new_bot_mobile/devices/bot_avatar.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/handoff/handoffs.dart';
import 'package:new_bot_mobile/handoff/handoff_page.dart';
import 'package:new_bot_mobile/runtime/model_page.dart';
import 'package:new_bot_mobile/chat/search_page.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/runtime/phone_settings.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

Future<void> editProfile(
  BuildContext context,
  PhoneRuntime runtime,
  Bot bot,
) async {
  final profile = runtime.store.bots.singleWhere((row) => row.id == bot.id);
  await page<void>(
    context,
    EditBot(
      runtime: runtime,
      profile: profile,
      initialName: profile.name.isEmpty
          ? bot.label(Strings.of(context))
          : profile.name,
    ),
  );
}

Future<void> localActions(
  BuildContext context,
  PhoneRuntime runtime,
  Bot bot,
  Handoffs? jobs, {
  String? content,
  int? anchor,
  VoidCallback? select,
  VoidCallback? remove,
}) async {
  final strings = Strings.of(context);
  final id = bot.id;
  final thread = runtime.phone.thread(bot);
  final text = content ?? thread.draft;
  String? choice;
  if (content != null) {
    choice = await choose(context, [
      strings.shareText,
      strings.copyText,
      strings.quote,
      if (select != null) strings.selectMany,
      strings.moreActions,
      if (remove != null) strings.removeItem,
    ], destructive: strings.removeItem);
    if (!context.mounted || choice == null) return;
    if (choice == strings.removeItem) {
      remove?.call();
      return;
    }
  }
  if (content == null || choice == strings.moreActions) {
    choice = await choose(context, [
      if (content == null) ...[
        strings.enableModel,
        if (runtime.active == null &&
            runtime.ready(id) &&
            text.trim().isNotEmpty)
          strings.shortTask,
        strings.pickFile,
        strings.pickPhoto,
        if (defaultTargetPlatform == TargetPlatform.iOS) strings.pasteImage,
        strings.takePhoto,
        strings.dictate,
        if (runtime.models.search) strings.webSearch,
      ] else
        strings.selectText,
      strings.keepText,
      strings.organize,
      if (jobs != null) strings.handoff,
      strings.rememberText,
      strings.saveFlow,
      strings.useFlow,
      if (content == null) strings.editBot,
    ]);
  }
  if (!context.mounted || choice == null) return;
  if (choice == strings.shortTask) {
    if (thread.draft == text) await runtime.send(id, task: true);
    return;
  }
  if (choice == strings.selectMany) {
    select?.call();
    return;
  }
  if (choice == strings.copyText) {
    copyText(text);
    return;
  }
  if (choice == strings.selectText) {
    await revise(context, choice, text, action: strings.done);
    return;
  }
  if (choice == strings.quote) {
    appendDraft(runtime, id, '> ${text.replaceAll('\n', '\n> ')}\n');
    return;
  }
  if (choice == strings.shareText) return share(context, text);
  if (choice == strings.pasteImage) return pasteImage(context, runtime, id);
  if (choice == strings.pickFile) return importFile(context, runtime, id);
  if (choice == strings.pickPhoto || choice == strings.takePhoto) {
    return attachImage(context, runtime, id, choice == strings.takePhoto);
  }
  if (choice == strings.webSearch) {
    final result = await page<String>(context, SearchPage(runtime.models));
    if (context.mounted && result != null && result.trim().isNotEmpty) {
      appendDraft(runtime, id, result);
    }
    return;
  }
  if (choice == strings.dictate) return dictate(context, runtime, id);
  if (choice == strings.editBot) return editProfile(context, runtime, bot);
  if (choice == strings.enableModel) {
    await page<void>(context, ModelPage(runtime, id));
    return;
  }
  if (choice == strings.handoff && jobs != null) {
    openHandoff(context, jobs, id, text, anchor: anchor);
    return;
  }
  if (choice == strings.keepText || choice == strings.saveFlow) {
    return retain(context, runtime, id, text, flow: choice == strings.saveFlow);
  }
  if (choice == strings.rememberText) {
    final profile = runtime.store.bots.singleWhere((item) => item.id == id);
    final value = await revise(
      context,
      strings.memory,
      [if (profile.memory.isNotEmpty) profile.memory, text].join('\n'),
    );
    if (value == null || !context.mounted) return;
    if (value.length > 1200) return notice(context, strings.localLong);
    runtime.saveBot(id, profile.name, profile.duty, value);
    return;
  }
  String? instruction;
  if (choice == strings.organize) {
    instruction = await choose(context, [
      strings.summary,
      strings.todos,
      strings.rewrite,
    ]);
  } else {
    final flows = runtime.store.notes(id, kind: 'flow');
    if (flows.isEmpty) return notice(context, strings.noItems);
    final names = {
      for (final note in flows)
        '${note.id} · ${note.body.split('\n').first}': note,
    };
    final flow = names[await choose(context, names.keys)];
    if (flow != null) instruction = '${strings.flowPrompt}\n${flow.body}';
  }
  if (!context.mounted || instruction == null) return;
  final input = await revise(
    context,
    choice,
    '$instruction\n\n${strings.materials}\n$text',
    action: strings.useDraft,
    help: strings.localIntro,
  );
  if (input != null) {
    if (content != null) {
      appendDraft(runtime, id, input);
    } else {
      runtime.edit(id, input);
      runtime.refresh(id);
    }
  }
}

Future<void> openNote(
  BuildContext context,
  PhoneRuntime runtime,
  Bot bot,
  Note item,
) async {
  final strings = Strings.of(context);
  final flow = item.kind == 'flow';
  final id = bot.id;
  final navigator = Navigator.of(context);
  await page<void>(
    context,
    Reader(
      flow ? strings.flows : strings.materials,
      item.body,
      actions: [
        CupertinoButton(
          onPressed: () {
            final draft = runtime.phone.thread(bot).draft;
            if (flow) {
              runtime.edit(
                id,
                '${strings.flowPrompt}\n${item.body}\n\n${strings.materials}\n$draft',
              );
              runtime.refresh(id);
            } else {
              appendDraft(runtime, id, item.body);
            }
            navigator.pop();
          },
          child: Text(flow ? strings.useFlow : strings.useDraft),
        ),
        CupertinoButton(
          onPressed: () => share(context, item.body),
          child: Text(strings.shareText),
        ),
        CupertinoButton(
          onPressed: () async {
            if (await confirm(
                  context,
                  strings.removeItem,
                  strings.confirmRemove,
                ) &&
                context.mounted) {
              runtime.store.removeNote(id, item.id);
              runtime.refresh(id);
              navigator.pop();
            }
          },
          child: Text(strings.removeItem),
        ),
      ],
    ),
  );
}

class DraftImage extends StatelessWidget {
  const DraftImage(this.runtime, this.id, {super.key});
  final PhoneRuntime runtime;
  final String id;
  @override
  Widget build(BuildContext context) {
    final source = runtime.store.option('image/$id');
    if (source == null || source.isEmpty) return const SizedBox.shrink();
    return Row(
      children: [
        Image.memory(
          base64Decode(source.split(',').last),
          cacheWidth: 160,
          width: 54,
          height: 48,
        ),
        Expanded(
          child: Text(Strings.of(context).imageHelp, style: Font.detail),
        ),
        CupertinoButton(
          onPressed: runtime.active == id
              ? null
              : () => runtime.change('image/$id', ''),
          child: const Icon(CupertinoIcons.xmark_circle),
        ),
      ],
    );
  }
}
