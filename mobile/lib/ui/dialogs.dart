import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/navigation.dart';

Future<String?> choose(
  BuildContext context,
  Iterable<String> choices, {
  String? title,
  String? destructive,
  Listenable? guard,
  bool Function()? valid,
}) => showCupertinoModalPopup<String>(
  context: context,
  builder: (context) => _guarded(
    guard,
    valid,
    CupertinoActionSheet(
      title: title == null ? null : Text(title),
      actions: [
        for (final label in choices)
          CupertinoActionSheetAction(
            isDestructiveAction: label == destructive,
            onPressed: () => Navigator.pop(context, label),
            child: Text(label),
          ),
      ],
      cancelButton: CupertinoActionSheetAction(
        onPressed: () => Navigator.pop(context),
        child: Text(Strings.of(context).cancel),
      ),
    ),
  ),
);

Future<bool> confirm(
  BuildContext context,
  String title,
  String message, {
  Widget? preview,
  bool destructive = false,
  Listenable? guard,
  bool Function()? valid,
}) async {
  final strings = Strings.of(context);
  return await showCupertinoDialog<bool>(
        context: context,
        builder: (context) => _guarded(
          guard,
          valid,
          CupertinoAlertDialog(
            title: Text(title),
            content: Column(children: [?preview, Text(message)]),
            actions: [
              CupertinoDialogAction(
                onPressed: () => Navigator.pop(context),
                child: Text(strings.cancel),
              ),
              CupertinoDialogAction(
                isDestructiveAction: destructive,
                onPressed: () => Navigator.pop(context, true),
                child: Text(title),
              ),
            ],
          ),
        ),
      ) ??
      false;
}

Future<void> notice(BuildContext context, String text) =>
    showCupertinoDialog<void>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        content: Text(text),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: Text(Strings.of(context).done),
          ),
        ],
      ),
    );

Future<String?> revise(
  BuildContext context,
  String title,
  String value, {
  String? help,
  String? action,
  Listenable? guard,
  bool Function()? valid,
}) => page<String>(
  context,
  _guarded(guard, valid, _Revision(title, value, help, action)),
);

Widget _guarded(Listenable? guard, bool Function()? valid, Widget child) {
  if (guard == null || valid == null) return child;
  return ListenableBuilder(
    listenable: guard,
    builder: (context, _) => valid()
        ? child
        : CupertinoAlertDialog(
            content: Text(Strings.of(context).offline),
            actions: [
              CupertinoDialogAction(
                onPressed: () => Navigator.pop(context),
                child: Text(Strings.of(context).done),
              ),
            ],
          ),
  );
}

class _Revision extends StatefulWidget {
  const _Revision(this.title, this.input, this.help, this.action);
  final String title, input;
  final String? help, action;
  @override
  State<_Revision> createState() => _RevisionState();
}

class _RevisionState extends State<_Revision> {
  late final text = TextEditingController(text: widget.input);
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
    navigationBar: CupertinoNavigationBar(
      middle: Text(widget.title),
      trailing: CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: () => Navigator.pop(context, text.text),
        child: Text(widget.action ?? Strings.of(context).save),
      ),
    ),
    child: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            if (widget.help case final help?)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(help, style: Font.preview),
              ),
            Expanded(
              child: CupertinoTextField(
                decoration: fieldSurface(context),
                controller: text,
                expands: true,
                minLines: null,
                maxLines: null,
                textAlignVertical: TextAlignVertical.top,
                padding: const EdgeInsets.all(14),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
