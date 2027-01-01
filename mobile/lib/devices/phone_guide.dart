import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/chat/chat_page.dart';
import 'package:new_bot_mobile/chat/local_actions.dart';
import 'package:new_bot_mobile/chat/materials.dart';
import 'package:new_bot_mobile/devices/bot_avatar.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/devices/welcome.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/handoff/handoffs.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/runtime/phone_runtime.dart';
import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:new_bot_mobile/runtime/phone_settings.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/settings/services.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

const isPhoneGuideVisible = false;

const _steps = ['hello', 'hire', 'decide', 'report', 'flow', 'memory'];
int completedSteps(PhoneRuntime local) =>
    _steps.where(local.store.guideDone).length;

class PhoneGuide extends StatefulWidget {
  const PhoneGuide(this.links, {super.key, this.jobs});
  final List<ComputerLink> links;
  final Handoffs? jobs;
  @override
  State<PhoneGuide> createState() => _GuideState();
}

class _GuideState extends State<PhoneGuide> {
  Future<void> realRequest(PhoneRuntime local, Bot bot) async {
    final s = Strings.of(context);
    final id = bot.id;
    if (!local.ready(id)) {
      await page<Device>(context, Models(widget.links));
      if (!mounted || !local.ready(id)) return;
    }
    final thread = local.phone.thread(bot);
    if (thread.draft.isEmpty &&
        (local.store.option('image/$id') ?? '').isEmpty) {
      final text = await revise(
        context,
        s.guideTry,
        s.guideAsk,
        help: s.guideDraft,
        action: s.useDraft,
      );
      if (!mounted || text == null || text.trim().isEmpty) return;
      appendDraft(local, id, text);
    }
    thread.open();
    try {
      await page<Device>(
        context,
        ChatPage(
          devices: [local.phone],
          device: local.phone,
          bot: bot,
          action: null,
          handoffs: widget.jobs,
        ),
      );
    } finally {
      if (mounted) thread.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final local = PhoneScope.of(context)!;
    final main = local.bots.firstWhere((bot) => bot.id == 'chief');
    final progress = completedSteps(local);
    final complete = progress == _steps.length;
    void close() {
      local.change('guide', 'paused');
      Navigator.pop(context);
    }

    void example() => page<void>(
      context,
      Builder(
        builder: (context) =>
            Welcome(practice: true, finish: () => Navigator.pop(context)),
      ),
    );
    Widget step(String key, String title, String detail, VoidCallback open) {
      final done = local.store.guideDone(key);
      return Entry(
        title,
        subtitle: detail,
        leading: Icon(
          done ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
          color: (done ? Palette.online : Palette.accent).resolveFrom(context),
        ),
        open: open,
      );
    }

    return DetailPage(s.guideTitle, [
      if (complete)
        Section([
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                const Icon(
                  CupertinoIcons.star_fill,
                  color: CupertinoColors.systemYellow,
                  size: 44,
                ),
                const SizedBox(height: 8),
                Text(s.guideReward, style: Font.title),
                const SizedBox(height: 10),
                Text(
                  s.guideThanks,
                  style: Font.body,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ]),
      Section([
        Entry(
          main.label(s),
          leading: BotAvatar(main, size: 42),
          subtitle: '${s.chooseLook} · ${s.callMe}',
          open: () => editProfile(context, local, main),
        ),
        Entry(
          s.modelServices,
          icon: CupertinoIcons.cube,
          subtitle: local.recipient(main.id) ?? s.guideModel,
          open: () => page<Device>(context, Models(widget.links)),
        ),
        Entry(
          s.firstTrial,
          icon: CupertinoIcons.sparkles,
          subtitle: s.firstPractice,
          open: example,
        ),
      ], label: s.guideStart),
      Section([
        step(
          'hello',
          s.guideHello,
          s.guideReal,
          () => realRequest(local, main),
        ),
        step(
          'hire',
          s.guideHire,
          s.guideHireHint,
          () => page<void>(context, EditBot(runtime: local)),
        ),
        step('decide', s.guideDecision, s.guideAnswerHint, example),
        step(
          'report',
          s.guideRead,
          s.guideReadHint,
          () => exampleReport(context),
        ),
        step(
          'flow',
          s.guideFlow,
          s.guideFlowHint,
          () => retain(context, local, main.id, s.guideFlowExample, flow: true),
        ),
        step(
          'memory',
          s.guideMemory,
          s.guideMemoryHint,
          () => editProfile(context, local, main),
        ),
      ], label: '${s.guideTitle} · $progress / 6'),
      Caption(s.guideSkill),
      Caption(s.firstPrivacy),
      CupertinoButton(
        onPressed: close,
        child: Text(complete ? s.done : s.guidePause),
      ),
    ]);
  }
}

class GuideReminder extends StatelessWidget {
  const GuideReminder(this.local, {super.key});
  final PhoneRuntime local;
  @override
  Widget build(BuildContext context) {
    final guide = local.store.option('guide');
    final s = Strings.of(context);
    if (guide == null || guide == 'hidden' || completedSteps(local) >= 6) {
      return const SizedBox.shrink();
    }
    return Section([
      Entry(
        s.guideResume,
        subtitle: '${completedSteps(local)} / 6',
        leading: const Icon(CupertinoIcons.sparkles),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => local.change('guide', 'hidden'),
          child: Icon(CupertinoIcons.xmark, semanticLabel: s.firstSkip),
        ),
        open: () => page<void>(context, const PhoneGuide([])),
      ),
    ]);
  }
}
