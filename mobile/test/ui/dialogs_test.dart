import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/app.dart';
import 'package:new_bot_mobile/ui/dialogs.dart';

void main() {
  Future<BuildContext> open(WidgetTester tester) async {
    await tester.pumpWidget(
      const NewBot(home: CupertinoPageScaffold(child: Text('Home'))),
    );
    return tester.element(find.text('Home'));
  }

  testWidgets('Cancelling a choice returns no selection', (tester) async {
    final context = await open(tester);
    final result = choose(context, ['First', 'Second']);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await result, isNull);
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('Expired access hides the prompt and prevents confirmation', (
    tester,
  ) async {
    final context = await open(tester);
    final access = ValueNotifier(true);
    addTearDown(access.dispose);
    final result = confirm(
      context,
      'Apply',
      'Private change',
      guard: access,
      valid: () => access.value,
    );
    await tester.pumpAndSettle();
    expect(find.text('Private change'), findsOneWidget);
    access.value = false;
    await tester.pumpAndSettle();
    expect(find.text('Private change'), findsNothing);
    expect(find.text('Apply'), findsNothing);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(await result, isFalse);
  });

  testWidgets('Expired access closes an edit without saving the draft', (
    tester,
  ) async {
    final context = await open(tester);
    final access = ValueNotifier(true);
    addTearDown(access.dispose);
    final result = revise(
      context,
      'Edit',
      'Original',
      guard: access,
      valid: () => access.value,
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'Private draft');
    access.value = false;
    await tester.pumpAndSettle();
    expect(find.byType(EditableText), findsNothing);
    expect(find.text('Save'), findsNothing);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(await result, isNull);
    expect(find.text('Home'), findsOneWidget);
  });
}
