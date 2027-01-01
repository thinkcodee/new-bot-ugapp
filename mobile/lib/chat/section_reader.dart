import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/generated/strings.dart';
import 'package:new_bot_mobile/settings/sections.dart';
import 'package:new_bot_mobile/theme.dart';

class SectionReader extends StatefulWidget {
  const SectionReader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.sections,
    required this.initial,
    required this.onRead,
    this.follow,
  });
  final String title, subtitle;
  final List<(String, Widget)> sections;
  final int initial;
  final ValueChanged<int> onRead;
  final VoidCallback? follow;
  @override
  State<SectionReader> createState() => _SectionReaderState();
}

class _SectionReaderState extends State<SectionReader> {
  late int index = widget.initial.clamp(0, widget.sections.length - 1);
  void select(int next) {
    setState(() => index = next);
    widget.onRead(next);
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final parts = widget.sections;
    final choices = {
      for (final (number, part) in parts.indexed) number: part.$1,
    };
    return CupertinoPageScaffold(
      backgroundColor: Palette.side.resolveFrom(context),
      navigationBar: CupertinoNavigationBar(middle: Text(s.readReport)),
      child: SafeArea(
        child: ListView(
          key: ValueKey(index),
          padding: const EdgeInsets.all(16),
          children: [
            Section([
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      widget.title,
                      style: Font.title.copyWith(fontSize: 22),
                    ),
                    const SizedBox(height: 10),
                    Caption(widget.subtitle),
                    if (choices.length > 1)
                      if (choices.length <= 3 &&
                          choices.values.every((value) => value.length <= 12) &&
                          MediaQuery.textScalerOf(context).scale(14) < 19)
                        Options(choices, index, select)
                      else
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final entry in choices.entries)
                                CupertinoButton(
                                  padding: const EdgeInsets.all(8),
                                  onPressed: () => select(entry.key),
                                  child: Text(
                                    entry.value,
                                    style: entry.key == index
                                        ? Font.name
                                        : Font.preview,
                                  ),
                                ),
                            ],
                          ),
                        ),
                    parts[index].$2,
                  ],
                ),
              ),
            ]),
            if (index + 1 < parts.length)
              CupertinoButton.filled(
                borderRadius: cardRadius,
                onPressed: () => select(index + 1),
                child: Text(
                  '${s.nextPart} · ${parts[index + 1].$1}',
                  textAlign: TextAlign.center,
                ),
              )
            else if (widget.follow != null)
              CupertinoButton.filled(
                onPressed: widget.follow,
                child: Text(s.followUpReport),
              ),
            const SizedBox(height: 10),
            Caption('${index + 1} / ${parts.length}'),
          ],
        ),
      ),
    );
  }
}
