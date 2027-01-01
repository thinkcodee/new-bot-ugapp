import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/theme.dart';

class DecisionChoices extends StatelessWidget {
  const DecisionChoices({
    super.key,
    required this.question,
    required this.canAnswer,
    required this.canWrite,
    required this.canIgnore,
    required this.busy,
    required this.replying,
    required this.hint,
    required this.draft,
    required this.edit,
    required this.answer,
    required this.ignore,
  });
  final Question question;
  final String hint;
  final bool canAnswer, canWrite, canIgnore, busy, replying;
  final String? draft;
  final ValueChanged<String?> edit;
  final void Function(String text, bool free) answer;
  final VoidCallback ignore;

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final detail = Font.preview.copyWith(color: Palette.islandDetail);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 4, 2, 16),
            child: Text(
              question.text,
              style: Font.name.copyWith(
                fontSize: 18,
                color: CupertinoColors.white,
              ),
            ),
          ),
          if (draft case final text? when canWrite) ...[
            _AnswerField(text, busy, edit),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                CupertinoButton(
                  padding: const EdgeInsets.all(6),
                  onPressed: busy ? null : () => edit(null),
                  child: Text(strings.back, style: detail),
                ),
                CupertinoButton(
                  padding: const EdgeInsets.all(6),
                  onPressed: busy || replying || text.trim().isEmpty
                      ? null
                      : () => answer(text.trim(), true),
                  child: Text(
                    strings.generate,
                    style: Font.name.copyWith(
                      color: replying || text.trim().isEmpty
                          ? Palette.islandDetail
                          : CupertinoColors.white,
                    ),
                  ),
                ),
              ],
            ),
          ] else ...[
            if (canAnswer)
              Wrap(
                spacing: 7,
                runSpacing: 8,
                children: [
                  for (final (index, text) in question.answers.indexed)
                    CupertinoButton(
                      borderRadius: pillRadius,
                      color: index == 0
                          ? CupertinoColors.white
                          : Palette.islandChoice,
                      disabledColor: Palette.islandChoice,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      onPressed: busy || replying
                          ? null
                          : () => answer(text, false),
                      child: Text(
                        text,
                        style: Font.name.copyWith(
                          fontSize: 15,
                          color: index == 0 && !busy && !replying
                              ? Palette.island
                              : CupertinoColors.white,
                        ),
                      ),
                    ),
                ],
              )
            else
              Text(hint, style: detail),
            if (canWrite || canIgnore)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (canWrite)
                    Flexible(
                      child: CupertinoButton(
                        padding: const EdgeInsets.all(5),
                        onPressed: busy ? null : () => edit(''),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              CupertinoIcons.pencil,
                              size: 18,
                              color: Palette.islandDetail,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(strings.writeAnswer, style: detail),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    const Spacer(),
                  if (canIgnore)
                    Flexible(
                      child: CupertinoButton(
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.all(5),
                        onPressed: busy ? null : ignore,
                        child: Text(strings.ignore, style: detail),
                      ),
                    ),
                ],
              ),
          ],
          if (canAnswer && replying) Text(hint, style: detail),
        ],
      ),
    );
  }
}

class _AnswerField extends StatefulWidget {
  const _AnswerField(this.initial, this.busy, this.edit);
  final String initial;
  final bool busy;
  final ValueChanged<String> edit;
  @override
  State<_AnswerField> createState() => _AnswerFieldState();
}

class _AnswerFieldState extends State<_AnswerField> {
  late final controller = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CupertinoTextField(
    autofocus: true,
    enabled: !widget.busy,
    controller: controller,
    padding: const EdgeInsets.all(12),
    decoration: const BoxDecoration(
      color: Palette.islandChoice,
      borderRadius: cardRadius,
    ),
    style: Font.body.copyWith(color: CupertinoColors.white),
    cursorColor: CupertinoColors.white,
    maxLength: 2000,
    maxLines: 4,
    minLines: 1,
    onChanged: widget.edit,
  );
}

class DecisionUndo extends StatelessWidget {
  const DecisionUndo({super.key, required this.failure, required this.restore});
  final String? failure;
  final VoidCallback? restore;
  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    return Positioned(
      left: 0,
      right: 0,
      bottom: 80,
      child: Center(
        child: CupertinoButton(
          color: Palette.island,
          borderRadius: pillRadius,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          onPressed: restore,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  failure ?? strings.ignoredQuestion,
                  style: Font.preview.copyWith(color: Palette.islandDetail),
                ),
              ),
              const SizedBox(width: 14),
              Text(
                strings.undo,
                style: Font.name.copyWith(color: CupertinoColors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
