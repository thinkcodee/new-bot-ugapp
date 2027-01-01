import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/chat/reading.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/theme.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';

class UnconfirmedMessage extends StatelessWidget {
  const UnconfirmedMessage({
    super.key,
    required this.text,
    required this.link,
    required this.valid,
    required this.discard,
  });

  final String text;
  final ComputerLink link;
  final bool Function() valid;
  final VoidCallback discard;

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(strings.remotePendingMessage, style: Font.detail),
        Text(text, style: Font.body),
        Wrap(
          children: [
            CupertinoButton(
              onPressed: () => copyText(text),
              child: Text(strings.copyText),
            ),
            CupertinoButton(
              onPressed: () async {
                if (await confirm(
                      context,
                      strings.deleteReceipt,
                      strings.remoteDiscardNotice,
                      destructive: true,
                      guard: link,
                      valid: valid,
                    ) &&
                    context.mounted &&
                    valid()) {
                  discard();
                }
              },
              child: Text(strings.deleteReceipt),
            ),
          ],
        ),
      ],
    );
  }
}
