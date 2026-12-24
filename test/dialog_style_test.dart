import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:expiry_keeper/main.dart' as app;

void main() {
  testWidgets('手动录入是居中弹窗，带「关闭」按钮，点了能关', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await app.store.load();
    await tester.pumpWidget(const app.ExpiryApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.edit_note_rounded).first);
    await tester.pumpAndSettle();

    expect(find.text('手动录入'), findsWidgets);
    expect(find.byType(Dialog), findsOneWidget, reason: '手动录入应为屏幕中间悬浮弹窗（Dialog）');
    expect(find.text('关闭'), findsOneWidget, reason: '弹窗右上角应有明确的关闭按钮');

    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing, reason: '点关闭后弹窗应消失');
  });
}
