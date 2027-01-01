import 'package:new_bot_mobile/theme.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';

class DecisionPage extends StatefulWidget {
  const DecisionPage(this.link, this.bot, this.question, {super.key});
  final ComputerLink link;
  final String bot;
  final Question question;
  @override
  State<DecisionPage> createState() => _DecisionState();
}

class _DecisionState extends State<DecisionPage> {
  ComputerLink get link => widget.link;
  late final generation = link.generation;
  late final grant = link.session?.grant;
  late final recipient = link.session?.recipient;
  late final desktop = link.can('execute');
  bool sending = false;
  bool get valid =>
      link.generation == generation &&
      link.can('read') &&
      link.session?.grant == grant &&
      link.session?.recipient == recipient &&
      desktop == link.can('execute') &&
      link.session?.threads[widget.bot]?.questions.any(
            widget.question.matches,
          ) ==
          true;
  Future<void> answer(String text) async {
    if (sending ||
        !valid ||
        link.acting ||
        !link.can('decide') ||
        !link.can('send') ||
        recipient == null) {
      return;
    }
    setState(() => sending = true);
    try {
      await link.send(widget.bot, question: widget.question, answer: text);
      if (mounted) Navigator.pop(context);
    } on Exception {
      if (mounted) await notice(context, Strings.of(context).remoteFailure);
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return ListenableBuilder(
      listenable: link,
      builder: (context, _) {
        return DetailPage(s.waitingForYou, [
          if (!valid)
            Caption(s.questionExpired)
          else ...[
            Section([
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(widget.question.text, style: Font.body),
              ),
            ], label: link.names[widget.bot]),
            if (link.can('send') &&
                link.can('decide') &&
                recipient != null) ...[
              Caption(desktop ? s.remoteExecution : recipient!),
              Section([
                for (final choice in widget.question.answers)
                  CupertinoButton(
                    onPressed: sending || link.acting
                        ? null
                        : () => answer(choice),
                    child: Text(choice, textAlign: TextAlign.center),
                  ),
              ]),
              if (sending) const CupertinoActivityIndicator(),
            ] else
              Caption(s.remoteRead),
          ],
        ]);
      },
    );
  }
}
