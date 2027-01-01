import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/devices/bot_row.dart';
import 'package:new_bot_mobile/pairing/protocol.dart';
import 'package:new_bot_mobile/pairing/remote_chat.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/pairing/connect_page.dart';
import 'package:new_bot_mobile/theme.dart';

class SharedBots extends StatefulWidget {
  const SharedBots({
    super.key,
    required this.link,
    required this.devices,
    required this.onChanged,
  });
  final List<Device> devices;
  final ValueChanged<Device> onChanged;

  final ComputerLink link;
  @override
  State<SharedBots> createState() => _SharedBotsState();
}

class _SharedBotsState extends State<SharedBots> {
  ComputerLink get link => widget.link;
  final folded = <String>{'archived', 'hidden'};

  void open(Bot bot) =>
      openRemoteChat(context, link, widget.devices, widget.onChanged, bot.id);

  String? status(Bot bot) {
    final strings = Strings.of(context);
    final thread = link.session?.threads[bot.id];
    if (thread == null) return null;
    final parts = [
      if (thread.questions.isNotEmpty)
        '${thread.questions.length} · ${strings.waitingForYou}',
      if (thread.reply != null ||
          thread.tasks.any(
            (job) => job.status == 'running' || job.status == 'waiting',
          ))
        strings.remoteRunning,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  Widget row(String id) {
    final bot = link.bot(id);
    return BotRow(
      key: ValueKey(id),
      bot: bot,
      thread: link.computer!.thread(bot),
      status: status(bot),
      onOpen: link.can('read') ? () => open(bot) : null,
    );
  }

  Iterable<Widget> section(BotGroup group, int index) sync* {
    final strings = Strings.of(context);
    final key = group.kind == 'section' ? '$index/${group.name}' : group.kind;
    final collapsed = folded.contains(key);
    final name = switch (group.kind) {
      'pinned' => strings.pinnedGroup,
      'archived' => strings.archive,
      'hidden' => strings.remoteHidden,
      'other' => strings.remoteOther,
      _ => group.name ?? strings.remoteOther,
    };
    final soft = Palette.soft.resolveFrom(context);
    yield CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      onPressed: () => setState(() {
        if (!folded.remove(key)) folded.add(key);
      }),
      child: Row(
        children: [
          if (group.kind == 'pinned') ...[
            Icon(CupertinoIcons.pin_fill, size: 14, color: soft),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Font.preview.copyWith(
                color: soft,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text('${group.ids.length}', style: Font.detail.copyWith(color: soft)),
          const SizedBox(width: 6),
          Icon(
            collapsed
                ? CupertinoIcons.chevron_right
                : CupertinoIcons.chevron_down,
            size: 12,
            color: soft,
          ),
        ],
      ),
    );
    if (collapsed) return;
    if (group.kind == 'pinned') {
      yield PinnedBots(
        items: group.ids.map(link.bot).toList(),
        device: link.computer!,
        open: open,
        status: status,
      );
    } else {
      for (final id in group.ids) {
        yield row(id);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    return ListView(
      key: PageStorageKey(link.computer?.id),
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 20),
      children: [
        if (link.problem != null || link.computer?.isOnline != true)
          ConnectionStatus(link)
        else if (link.names.isEmpty)
          Text(strings.noNames, style: Font.body)
        else if (link.groups.isEmpty) ...[
          if (!link.can('read'))
            Text(
              link.session == null ? strings.oldMac : strings.noAccess,
              style: Font.preview.copyWith(
                color: Palette.soft.resolveFrom(context),
              ),
            ),
          for (final id in link.names.keys) row(id),
        ] else
          for (final (index, group) in link.groups.indexed)
            ...section(group, index),
      ],
    );
  }
}

Future<void> renameComputer(BuildContext context, ComputerLink link) async {
  final strings = Strings.of(context);
  var input = link.computer?.name ?? '';
  final name = await showCupertinoDialog<String>(
    context: context,
    builder: (context) => CupertinoAlertDialog(
      title: Text(strings.rename),
      content: CupertinoTextField(
        decoration: fieldSurface(context),
        placeholder: input,
        onChanged: (value) => input = value,
        maxLength: 40,
        autofocus: true,
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
        CupertinoDialogAction(
          onPressed: () => Navigator.pop(context, input),
          child: Text(strings.save),
        ),
      ],
    ),
  );
  if (name == null || !context.mounted) return;
  try {
    link.rename(name);
  } on Exception {
    await showCupertinoDialog<void>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        content: Text(strings.localError),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: Text(strings.done),
          ),
        ],
      ),
    );
  }
}

Future<void> openRemoteChat(
  BuildContext context,
  ComputerLink link,
  List<Device> devices,
  ValueChanged<Device> onChanged,
  String id, {
  bool questions = false,
}) async {
  final device = link.computer;
  if (device == null || !link.can('read') || !link.names.containsKey(id)) {
    return;
  }
  final bot = link.bot(id);
  final thread = link.openChat(bot);
  final next = await Navigator.of(context).push(
    CupertinoPageRoute<Device>(
      builder: (_) => RemoteChat(
        link: link,
        device: device,
        devices: devices,
        bot: bot,
        showQuestions: questions,
      ),
    ),
  );
  if (!context.mounted) return;
  thread.close();
  if (next != null) onChanged(next);
}

Future<void> forgetComputer(BuildContext context, ComputerLink link) async {
  final strings = Strings.of(context);
  final confirmed = await showCupertinoDialog<bool>(
    context: context,
    builder: (context) => CupertinoAlertDialog(
      title: Text(strings.forget),
      content: Text(
        link.computer?.isOnline == true
            ? strings.forgetPrompt
            : strings.forgetOffline,
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.pop(context, false),
          child: Text(strings.cancel),
        ),
        CupertinoDialogAction(
          isDestructiveAction: true,
          onPressed: () => Navigator.pop(context, true),
          child: Text(strings.forget),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  final navigator = Navigator.of(context);
  final removed = await link.forget();
  if (!removed && navigator.mounted && link.computer == null) {
    await showCupertinoDialog<void>(
      context: navigator.context,
      builder: (context) => CupertinoAlertDialog(
        content: Text(strings.notConfirmed),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: Text(strings.done),
          ),
        ],
      ),
    );
  }
}
