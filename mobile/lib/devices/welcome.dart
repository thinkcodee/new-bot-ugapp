import 'package:new_bot_mobile/runtime/phone_scope.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/chat/reading.dart';
import 'package:new_bot_mobile/chat/section_reader.dart';
import 'package:new_bot_mobile/devices/bot_avatar.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

class Welcome extends StatefulWidget {
  const Welcome({
    super.key,
    required this.finish,
    this.pair,
    this.guide,
    this.practice = false,
  });
  final VoidCallback finish;
  final VoidCallback? pair, guide;
  final bool practice;
  @override
  State<Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<Welcome> {
  late bool practicing = widget.practice;
  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    if (practicing) {
      return _Practice(
        finish: widget.finish,
        back: widget.practice
            ? widget.finish
            : () => setState(() => practicing = false),
      );
    }
    return CupertinoPageScaffold(
      backgroundColor: Palette.side.resolveFrom(context),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(s.appName, style: Font.name),
                        CupertinoButton(
                          padding: EdgeInsets.zero,
                          onPressed: widget.finish,
                          child: Text(s.firstSkip, style: Font.preview),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: box.maxHeight * .08),
                  Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          BotAvatar(Bot('practice', ''), size: 66),
                          BotAvatar(Bot.chief, size: 108),
                          BotAvatar(
                            Bot(
                              'secretary',
                              '',
                              3,
                              null,
                              null,
                              botColors[1].toARGB32(),
                            ),
                            size: 63,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 26),
                  Text(
                    s.helloMobile,
                    style: Font.title,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    s.startPractice,
                    style: Font.body.copyWith(
                      color: Palette.soft.resolveFrom(context),
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: box.maxHeight * .09),
                  CupertinoButton.filled(
                    borderRadius: cardRadius,
                    onPressed: () => setState(() => practicing = true),
                    child: Text(s.firstTrial, textAlign: TextAlign.center),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    s.firstPractice,
                    textAlign: TextAlign.center,
                    style: Font.detail.copyWith(
                      color: Palette.soft.resolveFrom(context),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (widget.guide != null)
                    CupertinoButton(
                      onPressed: widget.guide,
                      child: Text(
                        s.firstIndependent,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  if (widget.pair != null)
                    CupertinoButton(
                      onPressed: widget.pair,
                      child: Text(s.firstPair, textAlign: TextAlign.center),
                    ),
                  CupertinoButton(
                    onPressed: widget.finish,
                    child: Text(
                      s.phoneOnly,
                      textAlign: TextAlign.center,
                      style: Font.name.copyWith(
                        color: Palette.soft.resolveFrom(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Practice extends StatefulWidget {
  const _Practice({required this.finish, required this.back});
  final VoidCallback finish, back;
  @override
  State<_Practice> createState() => _PracticeState();
}

class _PracticeState extends State<_Practice> {
  final draft = TextEditingController();
  bool prepared = false, sent = false;
  bool? checklist;
  void answer(bool value) {
    PhoneScope.of(context)?.change('guide/decide', 'done');
    setState(() => checklist = value);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!prepared) {
      draft.text = Strings.of(context).firstAsk;
      prepared = true;
    }
  }

  @override
  void dispose() {
    draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return CupertinoPageScaffold(
      backgroundColor: Palette.side.resolveFrom(context),
      navigationBar: CupertinoNavigationBar(
        leading: CupertinoNavigationBarBackButton(onPressed: widget.back),
        middle: Text(s.firstTrial),
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            Caption(s.firstExample),
            Section([
              Entry(
                s.practiceData,
                icon: CupertinoIcons.doc_text,
                open: () => page<void>(
                  context,
                  DetailPage(s.practiceData, [_Distribution()]),
                ),
              ),
            ]),
            if (!sent) ...[
              Caption(s.practiceHint),
              CupertinoTextField(
                controller: draft,
                decoration: fieldSurface(context),
                maxLength: 380,
                padding: const EdgeInsets.all(14),
                minLines: 3,
                maxLines: 6,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 14),
              CupertinoButton.filled(
                onPressed: draft.text.trim().isEmpty
                    ? null
                    : () {
                        FocusScope.of(context).unfocus();
                        setState(() => sent = true);
                      },
                child: Text(s.practiceSend, textAlign: TextAlign.center),
              ),
            ] else ...[
              Bubble(draft.text, mine: true, bot: Bot.chief),
              Bubble(s.firstAnswer, mine: false),
              Section([
                Entry(
                  s.practiceTitle,
                  icon: CupertinoIcons.doc_text,
                  subtitle: s.readReport,
                  open: () => exampleReport(context),
                ),
              ]),
              Text(s.firstDecision, style: Font.name),
              Wrap(
                children: [
                  CupertinoButton(
                    onPressed: () => answer(false),
                    child: Text(s.firstReview),
                  ),
                  CupertinoButton(
                    onPressed: () => answer(true),
                    child: Text(s.firstChecklist),
                  ),
                ],
              ),
              if (checklist case final value?) ...[
                Bubble(value ? s.firstList : s.firstPlan, mine: false),
                Caption(s.firstNext),
              ],
            ],
            CupertinoButton(onPressed: widget.finish, child: Text(s.phoneOnly)),
          ],
        ),
      ),
    );
  }
}

class _Distribution extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(s.practiceData, style: Font.name),
        for (final (label, count) in [
          (s.loginIssue, 46),
          (s.lateAlert, 32),
          (s.exportIssue, 22),
          (s.otherIssue, 28),
        ]) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: Text(label, style: Font.body)),
              Text('$count', style: Font.name),
            ],
          ),
          const SizedBox(height: 5),
          FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: count / 46,
            child: Container(
              height: 9,
              decoration: BoxDecoration(
                borderRadius: pillRadius,
                color: Palette.accent.resolveFrom(context),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

Future<void> exampleReport(BuildContext context, {bool preview = false}) async {
  final s = Strings.of(context);
  final local = PhoneScope.of(context);
  if (!preview) local?.change('guide/report', 'done');
  final section =
      int.tryParse(local?.store.option('example/section') ?? '') ?? 0;
  await page<void>(
    context,
    SectionReader(
      title: s.practiceTitle,
      subtitle: preview ? s.alertPreview : s.firstTrial,
      initial: section,
      onRead: (value) {
        if (!preview) local?.store.setOption('example/section', '$value');
      },
      sections: [
        (s.findings, Text(s.firstAnswer, style: Font.body)),
        (s.breakdown, _Distribution()),
        (s.suggestionsTab, Text(s.practiceDetails, style: Font.body)),
      ],
    ),
  );
}
