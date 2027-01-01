import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:intl/intl.dart';
import 'package:new_bot_mobile/chat/materials.dart';
import 'package:new_bot_mobile/devices/bot_avatar.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/settings/preferences.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';

String get cacheSize {
  final bytes = PaintingBinding.instance.imageCache.currentSizeBytes;
  return bytes < 1048576
      ? '${(bytes / 1024).ceil()} KB'
      : '${(bytes / 1048576).toStringAsFixed(1)} MB';
}

class _DeleteButton extends StatelessWidget {
  const _DeleteButton(this.title, this.message, this.action);
  final String title, message;
  final VoidCallback action;

  @override
  Widget build(BuildContext context) => CupertinoButton(
    onPressed: () async {
      if (await confirm(context, title, message, destructive: true) &&
          context.mounted) {
        savePreference(context, action);
      }
    },
    child: Text(
      title,
      style: TextStyle(
        color: CupertinoColors.destructiveRed.resolveFrom(context),
      ),
    ),
  );
}

class DataSettings extends StatefulWidget {
  const DataSettings({super.key});
  @override
  State<DataSettings> createState() => _DataSettingsState();
}

class _DataSettingsState extends State<DataSettings> {
  bool cleared = false;
  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final local = PhoneScope.of(context)!;
    final cache = PaintingBinding.instance.imageCache;
    final erase = PhoneScope.eraseAction(context);
    return DetailPage(s.data, [
      Section(
        [
          Entry(
            s.messages,
            hint: '${local.store.messageCount}',
            icon: CupertinoIcons.chat_bubble,
          ),
          Entry(
            s.library,
            hint: '${local.store.noteCount}',
            icon: CupertinoIcons.folder,
          ),
          Entry(s.imageCache, hint: cacheSize, icon: CupertinoIcons.photo),
        ],
        label: s.localData,
        inset: 48,
      ),
      Caption(s.cacheHelp),
      if (cache.currentSizeBytes == 0)
        Caption(cleared ? s.cleared : s.cacheEmpty)
      else
        CupertinoButton.filled(
          onPressed: () async {
            if (await confirm(context, s.clearCache, s.cacheHelp) && mounted) {
              cache.clear();
              setState(() => cleared = true);
            }
          },
          child: Text(s.clearCache),
        ),
      if (local.store.hasUpgradeCopies) ...[
        const SizedBox(height: 16),
        Caption(s.upgradeCopiesHelp),
        _DeleteButton(s.clearUpgradeCopies, s.upgradeCopiesHelp, () {
          local.store.removeUpgradeCopies();
          setState(() {});
        }),
      ],
      if (erase != null) ...[
        const SizedBox(height: 16),
        Caption(s.erasePhoneHelp),
        _DeleteButton(s.erasePhone, s.erasePhoneHelp, erase),
      ],
    ]);
  }
}

class RecycleBin extends StatelessWidget {
  const RecycleBin({super.key});
  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final local = PhoneScope.of(context)!;
    final items = local.recoverable;
    return DetailPage(s.recycleBin, [
      Caption(s.trashHelp),
      if (items.isEmpty)
        Section([Entry(s.emptyTrash, icon: CupertinoIcons.trash)])
      else
        for (final item in items)
          Section([
            Entry(
              item.bot.label(s),
              subtitle:
                  '${s.restoreUntil} ${DateFormat('MM/dd HH:mm').format(item.until.add(const Duration(hours: 8)))}',
              trailing: CupertinoButton(
                padding: const EdgeInsets.only(left: 8),
                onPressed: () =>
                    savePreference(context, () => local.restore(item.bot.id)),
                child: Text(s.restore),
              ),
            ),
            _DeleteButton(
              s.eraseBot,
              '${item.bot.label(s)}\n${s.eraseBotHelp}',
              () {
                if (!local.deleteBot(item.bot.id)) notice(context, s.trashBusy);
              },
            ),
          ]),
    ]);
  }
}

class Usage extends StatefulWidget {
  const Usage({super.key});
  @override
  State<Usage> createState() => _UsageState();
}

class _UsageState extends State<Usage> {
  bool week = false;
  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final local = PhoneScope.of(context)!;
    final now = DateTime.now().toUtc();
    final today = now.add(const Duration(hours: 8));
    final runs = local.store.usage(week: week, now: now);
    int sum(bool Function(UsageBucket) matches) =>
        runs.where(matches).fold(0, (total, item) => total + item.count);
    final bars = List.generate(
      week ? 7 : 6,
      (i) => sum((item) => item.bucket == i),
    );
    final peak = bars.fold(1, (a, b) => a > b ? a : b);
    final previous = sum((item) => item.task == null);
    final bots = local.bots;
    final ids = bots.map((bot) => bot.id).toSet();
    final removed = sum((item) => !ids.contains(item.bot));
    return DetailPage(s.usage, [
      Options(
        {false: s.today, true: s.week},
        week,
        (selected) => setState(() => week = selected),
      ),
      Section([
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Caption(s.completedRuns),
              Text('${sum((_) => true)}', style: Font.title),
              const SizedBox(height: 18),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final (i, n) in bars.indexed)
                    Expanded(
                      child: Column(
                        children: [
                          FittedBox(child: Text('$n', style: Font.detail)),
                          Container(
                            width: 18,
                            height: 3 + 86 * n / peak,
                            margin: const EdgeInsets.symmetric(vertical: 6),
                            decoration: BoxDecoration(
                              color: (n == 0 ? Palette.line : Palette.accent)
                                  .resolveFrom(context),
                              borderRadius: cardRadius,
                            ),
                          ),
                          FittedBox(
                            child: Text(
                              week
                                  ? DateFormat('M/d').format(
                                      today.subtract(Duration(days: 6 - i)),
                                    )
                                  : '${i * 4}',
                              style: Font.detail,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ]),
      Section([
        Entry(s.chatRuns, hint: '${sum((item) => item.task == false)}'),
        Entry(s.tasks, hint: '${sum((item) => item.task == true)}'),
        if (previous > 0) Entry(s.previousRuns, hint: '$previous'),
      ], label: s.bySource),
      Section(
        [
          for (final bot in bots)
            Entry(
              bot.label(s),
              hint: '${sum((item) => item.bot == bot.id)}',
              leading: BotAvatar(bot, size: 28),
            ),
          if (removed > 0)
            Entry(s.formerBots, hint: '$removed', icon: CupertinoIcons.trash),
        ],
        inset: 55,
        label: s.byBot,
      ),
      Caption(s.usageHelp),
    ]);
  }
}

class Community extends StatefulWidget {
  const Community({super.key});
  @override
  State<Community> createState() => _CommunityState();
}

class _CommunityState extends State<Community> {
  TextEditingController? feedback;
  bool saved = false;
  int? expanded;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    feedback ??= TextEditingController(
      text: PhoneScope.of(context)!.store.option('feedback'),
    );
  }

  @override
  void dispose() {
    feedback?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final local = PhoneScope.of(context)!;
    final s = Strings.of(context);
    final input = feedback!;
    return DetailPage(s.community, [
      Section([
        for (final (index, entry) in [
          (s.howConnect, s.pairHelp),
          (s.howOffline, s.offlineHelp),
        ].indexed)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Entry(
                entry.$1,
                trailing: Icon(
                  expanded == index
                      ? CupertinoIcons.chevron_down
                      : CupertinoIcons.chevron_right,
                  size: 14,
                ),
                open: () =>
                    setState(() => expanded = expanded == index ? null : index),
              ),
              if (expanded == index)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Caption(entry.$2),
                ),
            ],
          ),
      ], label: s.faq),
      Caption(s.feedback),
      CupertinoTextField(
        decoration: fieldSurface(context),
        controller: input,
        placeholder: s.feedbackHint,
        padding: const EdgeInsets.all(14),
        minLines: 1,
        maxLines: 8,
        maxLength: 4000,
        onChanged: (_) => setState(() => saved = false),
      ),
      const SizedBox(height: 14),
      Caption(saved ? s.feedbackSaved : s.feedbackPrivacy),
      CupertinoButton.filled(
        onPressed: () => savePreference(context, () {
          local.change('feedback', input.text);
          setState(() => saved = true);
          FocusScope.of(context).unfocus();
        }),
        child: Text(s.saveFeedback),
      ),
      CupertinoButton(
        onPressed: input.text.trim().isEmpty
            ? null
            : () => share(context, input.text),
        child: Text(s.shareText),
      ),
    ]);
  }
}
