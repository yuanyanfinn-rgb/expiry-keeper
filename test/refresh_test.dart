import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:expiry_keeper/main.dart' as app;

void main() {
  testWidgets('新增物料后列表立即刷新（不需切页面）', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await app.store.load();

    await tester.pumpWidget(const app.ExpiryApp());
    await tester.pumpAndSettle();

    // 切到「物料」页
    await tester.tap(find.byKey(const ValueKey('nav-1')));
    await tester.pumpAndSettle();

    final before = app.store.materials.length;

    // 等价于对话框里点「保存」：改数据 + notifyListeners
    final m = app.store.newMaterial()..name = '刷新测试物料';
    app.store.upsertMaterial(m);
    await tester.pumpAndSettle();

    expect(app.store.materials.length, before + 1, reason: 'store 应已新增');
    // 新增物料归入未分类，位于列表末尾，滚动到它确认界面已刷新
    await tester.scrollUntilVisible(find.text('刷新测试物料'), 300,
        scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    expect(find.text('刷新测试物料'), findsWidgets, reason: '界面应立刻显示，不需要切页面');
  });

  testWidgets('删除物料后列表立即刷新', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await app.store.load();
    final m = app.store.newMaterial()..name = '待删除物料';
    app.store.upsertMaterial(m);

    await tester.pumpWidget(const app.ExpiryApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-1')));
    await tester.pumpAndSettle();
    // 内置清单较长，新增物料在未分类末尾，先滚动到它
    await tester.scrollUntilVisible(find.text('待删除物料'), 300,
        scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    expect(find.text('待删除物料'), findsWidgets);

    app.store.deleteMaterial(m.id);
    await tester.pumpAndSettle();
    expect(find.text('待删除物料'), findsNothing, reason: '删除后应立即消失');
  });
}
