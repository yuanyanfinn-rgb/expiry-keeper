import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:expiry_keeper/ui/datetime_picker.dart';

void main() {
  testWidgets('自绘日期时间选择器：中文日历 + 时间滚轮，选择后返回所选时间', (tester) async {
    tester.view.physicalSize = const Size(1080, 2344);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    DateTime? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                result = await showAppDateTimePicker(
                  ctx,
                  initial: DateTime(2026, 12, 25, 21, 30),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('选择日期与时间'), findsOneWidget, reason: '标题为中文');
    expect(find.text('2026年12月'), findsOneWidget, reason: '月份标题为中文年月');
    expect(find.text('2026年12月25日 周五 · 21:30'), findsOneWidget, reason: '摘要为中文日期 + 24 小时制');
    expect(find.text('一'), findsOneWidget, reason: '星期表头从周一开始');
    expect(find.text('确定'), findsOneWidget);

    await tester.tap(find.text('24').first);
    await tester.pumpAndSettle();
    expect(find.text('2026年12月24日 周四 · 21:30'), findsOneWidget, reason: '点选日期后摘要即时更新');

    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(result, DateTime(2026, 12, 24, 21, 30));
  });

  testWidgets('仅选择时间：中文标题 + 24 小时制滚轮', (tester) async {
    TimeOfDay? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                result = await showAppTimePicker(
                  ctx,
                  initial: const TimeOfDay(hour: 21, minute: 0),
                  title: '每日打烊时间',
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('每日打烊时间'), findsOneWidget);
    expect(find.text('24 小时制 · 21:00'), findsOneWidget);
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(result, const TimeOfDay(hour: 21, minute: 0));
  });
}
