import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:expiry_keeper/main.dart' as app;

/// 动态字体（Dynamic Type）压力测试：1.6 倍字号下，四个主页面与常用弹窗不允许出现布局溢出
void main() {
  testWidgets('大字号 1.6x：四个主页面与手动录入弹窗不溢出', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await app.store.load();
    // 手机尺寸（约 411×892 dp）
    tester.view.physicalSize = const Size(1080, 2344);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(const app.ExpiryApp());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: '首页在大字号下溢出');

    for (final entry in {'nav-1': '物料页', 'nav-2': '台帐页', 'nav-3': '设置页'}.entries) {
      await tester.tap(find.byKey(ValueKey(entry.key)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '${entry.value}在大字号下溢出');
    }

    // 设置页里最长的分组行 + 数据行都已在上面滚到时校验；再打开手动录入弹窗
    await tester.tap(find.byKey(const ValueKey('nav-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_note_rounded).first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: '手动录入弹窗在大字号下溢出');
  });
}
