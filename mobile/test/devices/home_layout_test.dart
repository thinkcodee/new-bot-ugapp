import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_bot_mobile/devices/activity.dart';
import 'package:new_bot_mobile/devices/groups.dart';
import 'package:new_bot_mobile/main.dart' as app;
import 'package:new_bot_mobile/pairing/connect_page.dart';
import 'package:new_bot_mobile/runtime/phone_settings.dart';

import '../phone_test_host.dart';

void main() {
  phoneTestHost();
  Future<void> start(WidgetTester tester, {bool narrow = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = narrow
        ? const Size(320, 568)
        : const Size(412, 914);
    final platform = tester.platformDispatcher;
    platform.localesTestValue = [Locale(narrow ? 'en' : 'zh')];
    if (narrow) {
      platform.platformBrightnessTestValue = Brightness.dark;
      platform.textScaleFactorTestValue = 1.8;
    }
    addTearDown(() {
      tester.view.reset();
      platform.clearAllTestValues();
    });
    app.main();
    await enterPhone(tester, chinese: !narrow);
  }

  Future<void> tap(WidgetTester tester, Finder button) async {
    await tester.tap(button.hitTestable().first);
    await tester.pumpAndSettle();
  }

  testWidgets('Empty home has one inline create action and no model prompt', (
    tester,
  ) async {
    await start(tester);
    final create = find.text('新建 Bot');
    final heading = find.text('我的 Bot');
    expect(create, findsOneWidget);
    expect(
      tester.getCenter(create).dy,
      closeTo(tester.getCenter(heading).dy, 1),
    );
    expect(
      tester.getTopLeft(create).dx,
      greaterThan(tester.getTopRight(heading).dx),
    );
    expect(find.text('选择模型'), findsNothing);
    expect(find.bySemanticsLabel('整理置顶'), findsNothing);
    await tap(tester, create);
    expect(find.byType(EditBot), findsOneWidget);
    await tester.enterText(find.byType(EditableText).first, '新助手');
    await tester.pumpAndSettle();
    await tap(tester, find.text('保存'));
    expect(find.byType(EditBot), findsNothing);
    expect(find.text('新助手'), findsOneWidget);
    expect(
      tester.getCenter(create).dy,
      closeTo(tester.getCenter(heading).dy, 1),
    );
    await tap(tester, heading);
    expect(find.text('新助手'), findsNothing);
    await tap(tester, create);
    expect(find.byType(EditBot), findsOneWidget);
  });

  testWidgets(
    'Device switcher puts devices above a single row of working actions',
    (tester) async {
      await start(tester);
      await tap(tester, find.text('这台手机'));
      final activity = find.text('近况').hitTestable();
      final connect = find.text('连接电脑');
      final device = find.text('本机 · 独立使用');
      expect(find.text('所有设备的近况'), findsNothing);
      expect(activity, findsOneWidget);
      expect(
        tester.getBottomLeft(device).dy,
        lessThan(tester.getTopLeft(activity).dy),
      );
      expect(
        tester.getCenter(activity).dy,
        closeTo(tester.getCenter(connect).dy, 1),
      );
      expect(
        tester.getTopRight(activity).dx,
        lessThan(tester.getTopLeft(connect).dx),
      );
      await tap(tester, connect);
      expect(find.byType(ConnectPage), findsOneWidget);
      await tap(tester, find.text('取消'));
      await tap(tester, find.text('这台手机'));
      await tap(tester, activity);
      expect(find.byType(Activity), findsOneWidget);
    },
  );

  testWidgets(
    'Home plus groups actions in a menu and still opens pin management',
    (tester) async {
      await start(tester);
      await tap(tester, find.bySemanticsLabel('更多操作'));
      expect(find.byType(CupertinoActionSheet), findsNothing);
      expect(find.text('新建分组').hitTestable(), findsOneWidget);
      expect(find.text('添加模型服务').hitTestable(), findsOneWidget);
      expect(find.text('连接电脑').hitTestable(), findsOneWidget);
      await tap(tester, find.text('整理置顶'));
      expect(find.byType(ManagePins), findsOneWidget);
    },
  );

  testWidgets(
    'Large English type on a small phone keeps both shortcuts on one line',
    (tester) async {
      await start(tester, narrow: true);
      expect(
        tester.getCenter(find.text('New bot')).dy,
        closeTo(tester.getCenter(find.text('My bots')).dy, 1),
      );
      await tap(tester, find.text('This phone'));
      final activity = find.text('Activity').hitTestable();
      final connect = find.text('Connect a computer').hitTestable();
      expect(
        tester.getCenter(activity).dy,
        closeTo(tester.getCenter(connect).dy, 1),
      );
      expect(tester.takeException(), isNull);
      await tap(tester, connect);
      expect(find.byType(ConnectPage), findsOneWidget);
    },
  );
}
