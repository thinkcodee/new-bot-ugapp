import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/theme.dart';

class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 6, 10, 6),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: Font.title.copyWith(fontSize: 22, letterSpacing: -.5),
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    ),
  );
}

class DetailPage extends StatelessWidget {
  const DetailPage(this.title, this.children, {super.key, this.trailing});
  final Widget? trailing;
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
    backgroundColor: Palette.side.resolveFrom(context),
    navigationBar: CupertinoNavigationBar(
      middle: Text(title),
      trailing: trailing,
    ),
    child: SafeArea(
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: children,
      ),
    ),
  );
}

class Section extends StatelessWidget {
  const Section(this.children, {super.key, this.label, this.inset = 16});
  final List<Widget> children;
  final String? label;
  final double inset;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (label case final name?) Caption(name),
      Container(
        decoration: BoxDecoration(
          color: Palette.surface.resolveFrom(context),
          borderRadius: cardRadius,
        ),
        margin: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, row) in children.indexed) ...[
              if (i > 0)
                Container(
                  height: 1 / MediaQuery.devicePixelRatioOf(context),
                  color: Palette.line.resolveFrom(context),
                  margin: EdgeInsets.only(left: inset, right: 14),
                ),
              row,
            ],
          ],
        ),
      ),
    ],
  );
}

class Caption extends StatelessWidget {
  const Caption(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(3, 0, 3, 10),
    child: Text(
      text,
      style: Font.preview.copyWith(
        color: Palette.soft.resolveFrom(context),
        height: 1.5,
      ),
    ),
  );
}

class Entry extends StatelessWidget {
  const Entry(
    this.title, {
    super.key,
    this.hint,
    this.subtitle,
    this.leading,
    this.icon,
    this.trailing,
    this.open,
  });
  final String title;
  final String? hint, subtitle;
  final IconData? icon;
  final Widget? leading, trailing;
  final VoidCallback? open;
  @override
  Widget build(BuildContext context) {
    final soft = Palette.soft.resolveFrom(context);
    final ink = Palette.ink.resolveFrom(context);
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
      constraints: const BoxConstraints(minHeight: 52),
      child: Row(
        children: [
          if (leading != null || icon != null) ...[
            leading ?? Icon(icon, size: 21, color: ink),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: (subtitle == null ? Font.body : Font.name).copyWith(
                    color: ink,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle case final detail?)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      detail,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Font.detail.copyWith(color: soft),
                    ),
                  ),
              ],
            ),
          ),
          if (hint case final status?) ...[
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * .4,
              ),
              child: Text(
                status,
                textAlign: TextAlign.end,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Font.detail.copyWith(color: soft),
              ),
            ),
          ],
          if (trailing case final widget?)
            widget
          else if (open != null) ...[
            const SizedBox(width: 7),
            Icon(CupertinoIcons.chevron_right, size: 14, color: soft),
          ],
        ],
      ),
    );
    return open == null
        ? child
        : CupertinoButton(
            padding: EdgeInsets.zero,
            alignment: Alignment.centerLeft,
            onPressed: open,
            child: child,
          );
  }
}

class Options<T extends Object> extends StatelessWidget {
  const Options(
    this.values,
    this.selected,
    this.onChange, {
    super.key,
    this.label,
  });
  final String? label;
  final Map<T, String> values;
  final T selected;
  final ValueChanged<T> onChange;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (label case final name?) Caption(name),
      CupertinoSlidingSegmentedControl<T>(
        groupValue: selected,
        children: {
          for (final option in values.entries)
            option.key: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
              child: Text(
                option.value,
                style: Font.preview,
                textAlign: TextAlign.center,
              ),
            ),
        },
        onValueChanged: (value) {
          if (value != null) onChange(value);
        },
      ),
      const SizedBox(height: 18),
    ],
  );
}
