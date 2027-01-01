import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/theme.dart';

class Field extends StatelessWidget {
  const Field(
    this.label,
    this.controller, {
    super.key,
    this.placeholder,
    this.secret = false,
    this.lines = 1,
    this.limit = 200,
    this.onChange,
    this.trailing,
    this.keyboard,
    this.focus = false,
  });
  final String label;
  final TextEditingController controller;
  final String? placeholder;
  final bool secret, focus;
  final int lines, limit;
  final ValueChanged<String>? onChange;
  final Widget? trailing;
  final TextInputType? keyboard;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: Font.detail.copyWith(
                  color: Palette.soft.resolveFrom(context),
                ),
              ),
            ),
            ?trailing,
          ],
        ),
        CupertinoTextField(
          controller: controller,
          obscureText: secret,
          autofocus: focus,
          placeholder: placeholder,
          decoration: null,
          padding: const EdgeInsets.symmetric(vertical: 7),
          style: Font.body.copyWith(color: Palette.ink.resolveFrom(context)),
          placeholderStyle: Font.body.copyWith(
            color: Palette.soft.resolveFrom(context).withValues(alpha: .75),
          ),
          minLines: 1,
          maxLines: lines,
          maxLength: limit,
          onChanged: onChange,
          enableSuggestions: false,
          autocorrect: false,
          keyboardType: keyboard,
          smartDashesType: SmartDashesType.disabled,
          smartQuotesType: SmartQuotesType.disabled,
          clearButtonMode: secret
              ? OverlayVisibilityMode.never
              : OverlayVisibilityMode.editing,
        ),
      ],
    ),
  );
}
