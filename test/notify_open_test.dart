import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:expiry_keeper/main.dart' as app;
import 'package:expiry_keeper/models.dart';

void main() {
  const launch = MethodChannel('expiry/launch');

  Future<ExpiryRecord> seedRecord() async {
    SharedPreferences.setMockInitialValues({});
    await app.store.load();
    final p = parseCode('1704069127987680281*2*26-12-19 05:40*1*085');
    await app.store.addScannedRecords([p]);
    return app.store.records.firstWhere((r) => r.raw == p.raw);
  }

  testWidgets('冷启动点通知进入：直接弹出该物料的处理界面', (tester) async {
    final rec = await seedRecord();
    final messenger = tester.binding.defaultBinaryMessenger;
    String? pending = rec.id;
    messenger.setMockMethodCallHandler(launch, (call) async {
      if (call.method == 'takePendingRecord') {
        final id = pending;
        pending = null;
        return id;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launch, null));

    await tester.pumpWidget(const app.ExpiryApp());
    await tester.pumpAndSettle();

    expect(find.text('处理记录'), findsOneWidget, reason: '点通知进入应直接弹出该物料的处理界面');
    expect(find.byType(Dialog), findsOneWidget, reason: '处理界面应为屏幕中间的悬浮弹窗（Dialog），不是底部弹层');
    expect(find.text('关闭'), findsOneWidget, reason: '弹窗内应有关闭按钮');
    expect(find.text('珍珠 · 1 份'), findsOneWidget, reason: '弹层应显示通知对应的物料');
  });

  testWidgets('热启动（App 运行中点通知）：弹出对应物料的处理界面', (tester) async {
    final rec = await seedRecord();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(launch, (call) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(launch, null));

    await tester.pumpWidget(const app.ExpiryApp());
    await tester.pumpAndSettle();
    expect(find.text('处理记录'), findsNothing);

    // 模拟原生侧 invokeMethod('openRecord', id)
    await messenger.handlePlatformMessage(
      'expiry/launch',
      const StandardMethodCodec().encodeMethodCall(MethodCall('openRecord', rec.id)),
      (_) {},
    );
    await tester.pumpAndSettle();

    expect(find.text('处理记录'), findsOneWidget);
    expect(find.text('珍珠 · 1 份'), findsOneWidget);
  });

  testWidgets('通知对应记录已不存在时：不弹处理界面、不报错', (tester) async {
    await seedRecord();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        launch, (call) async => call.method == 'takePendingRecord' ? 'no-such-record' : null);
    addTearDown(() => messenger.setMockMethodCallHandler(launch, null));

    await tester.pumpWidget(const app.ExpiryApp());
    await tester.pumpAndSettle();

    expect(find.text('处理记录'), findsNothing);
    expect(tester.takeException(), null);
  });
}
