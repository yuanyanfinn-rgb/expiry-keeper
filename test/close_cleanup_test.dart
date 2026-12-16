import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:expiry_keeper/models.dart';
import 'package:expiry_keeper/store.dart';

void main() {
  ExpiryRecord rec(String id, DateTime expire, {String status = 'active'}) => ExpiryRecord(
        id: id,
        raw: 'raw-$id',
        codeId: '1704069127987680281',
        expireAt: expire.millisecondsSinceEpoch,
        materialName: '珍珠',
        scannedAt: DateTime.now().millisecondsSinceEpoch,
        status: status,
      );

  test('导出内容：只有 物料名称/效期/状态 三列，用 / 分隔，不含物料码', () {
    final exp = DateTime(2026, 12, 17, 23, 5);
    final active = rec('r1', exp);
    final done = rec('r2', exp, status: 'done');
    final csv = recordsToCsv([active, done]);
    final lines = csv.trim().split('\n');
    expect(lines.length, 2, reason: '每条记录一行');
    expect(csv.contains('物料码'), false);
    expect(csv.contains('1704069127987680281'), false);
    expect(csv.contains(','), false, reason: '不再用逗号 CSV');

    final p0 = lines[0].split('/');
    expect(p0.length, 3, reason: '每行三列：物料名称/效期/状态');
    expect(p0[0], '珍珠');
    expect(p0[1], '2026-12-17 23:05');
    expect(p0[2], isNotEmpty);

    final p1 = lines[1].split('/');
    expect(p1.length, 3);
    expect(p1[2], '已处理');
  });

  test('打烊清理：删除效期日期 ≤ 今天的在库记录（含打烊后才到期的），保留明天与已处理', () async {
    SharedPreferences.setMockInitialValues({});
    final s = Store();
    await s.load();
    final now = DateTime.now();
    final todayLate = DateTime(now.year, now.month, now.day, 23, 0);
    final yesterday = DateTime(now.year, now.month, now.day - 1, 12, 0);
    final tomorrowEarly = DateTime(now.year, now.month, now.day + 1, 0, 5);
    s.records = [
      rec('today-late', todayLate), // 今天 23:00（打烊 21:00 之后）→ 仍属今日过期 → 删
      rec('yesterday', yesterday), // 昨天 → 删
      rec('tomorrow', tomorrowEarly), // 明天 → 留
      rec('done-today', todayLate, status: 'done'), // 已处理 → 留
    ];

    final removed = s.cleanupTodayExpired();
    expect(removed, 2);
    expect(s.records.map((r) => r.id).toList(), ['tomorrow', 'done-today']);
  });

  test('打烊时间默认 21:00，修改后持久化', () async {
    SharedPreferences.setMockInitialValues({});
    final s = Store();
    await s.load();
    expect(s.closeH, 21);
    expect(s.closeM, 0);
    s.closeH = 22;
    s.closeM = 30;
    await s.save();

    final s2 = Store();
    await s2.load();
    expect(s2.closeH, 22);
    expect(s2.closeM, 30);
  });

  test('磁盘被原生打烊清理改过后：reloadFromDiskIfChanged 以磁盘为准', () async {
    SharedPreferences.setMockInitialValues({});
    final s = Store();
    await s.load();
    final now = DateTime.now();
    s.records = [
      rec('keep', DateTime(now.year, now.month, now.day + 1, 8, 0)),
      rec('gone', DateTime(now.year, now.month, now.day, 10, 0)),
    ];
    await s.save();

    // 模拟原生 ExpiryCloseReceiver 直接改 FlutterSharedPreferences：把 gone 删掉
    final sp = await SharedPreferences.getInstance();
    final j = jsonDecode(sp.getString('expiry.v1')!) as Map<String, dynamic>;
    (j['records'] as List).removeWhere((e) => (e as Map)['id'] == 'gone');
    await sp.setString('expiry.v1', jsonEncode(j));

    await s.reloadFromDiskIfChanged();
    expect(s.records.map((r) => r.id).toList(), ['keep']);
  });
}
