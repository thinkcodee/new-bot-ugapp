import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/chat/reading.dart';

void main() {
  Future<void> render(WidgetTester tester, String source) async {
    await tester.pumpWidget(
      NewBot(
        home: CupertinoPageScaffold(
          child: ListView(children: [Bubble(source, mine: false)]),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Sent Markdown documents render without changing the original text',
    (tester) async {
      const source = '## 用户笔记\n\n**内容：**测试';
      await tester.pumpWidget(
        const NewBot(
          home: CupertinoPageScaffold(child: Bubble(source, mine: true)),
        ),
      );
      expect(find.text('用户笔记', findRichText: true), findsWidgets);
      expect(find.text('内容：测试', findRichText: true), findsWidgets);
      expect(tester.widget<Bubble>(find.byType(Bubble)).text, source);
    },
  );
  testWidgets(
    'Long documents build their visible blocks and retain content at the end',
    (tester) async {
      final body = List.filled(240, 'A long paragraph. ' * 15).join('\n\n');
      final source = '## Opening\n\n$body\n\n## Closing';
      await tester.pumpWidget(NewBot(home: Reader('Article', source)));
      await tester.pumpAndSettle();
      expect(find.text('Opening', findRichText: true), findsWidgets);
      expect(find.text('Closing', findRichText: true), findsNothing);
      final viewport = find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;
      final scroll = tester.state<ScrollableState>(viewport);
      for (var page = 0; page < 5 && scroll.position.extentAfter > 0; page++) {
        scroll.position.jumpTo(scroll.position.maxScrollExtent);
        await tester.pumpAndSettle();
      }
      expect(find.text('Closing', findRichText: true), findsWidgets);
    },
  );
  testWidgets('Bold Chinese punctuation does not expose Markdown delimiters', (
    tester,
  ) async {
    await render(tester, '**进度：**已完成，见**「消息」**详情。');
    expect(find.text('进度：已完成，见「消息」详情。', findRichText: true), findsWidgets);
  });
  testWidgets(
    'A Markdown document in a single Markdown fence displays its headings and table cells',
    (tester) async {
      await render(
        tester,
        '```markdown\n## Report\n\n| Name | Value |\n| --- | --- |\n| **Total** | 12 |\n```',
      );
      expect(find.text('Report', findRichText: true), findsWidgets);
      expect(find.text('Total', findRichText: true), findsWidgets);
      expect(find.byType(Table), findsOneWidget);
    },
  );
  testWidgets(
    'Nested lists retain numbering and task boxes while code remains literal',
    (tester) async {
      await render(
        tester,
        '3. Third\n   - [x] Done\n   - [ ] Next\n\n```dart\n**literal**\n```',
      );
      expect(find.textContaining('3.', findRichText: true), findsWidgets);
      expect(find.textContaining('☑', findRichText: true), findsWidgets);
      expect(
        find.textContaining('**literal**', findRichText: true),
        findsWidgets,
      );
    },
  );
}
