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

  test('CSV 导出不含物料码列（表头和内容都没有）', () {
    final now = DateTime.now();
    final r = rec('r1', now.add(const Duration(hours: 5)));
    final csv = recordsToCsv([r]);
    final head = csv.split('\n').first;
    expect(head.contains('物料码'), false, reason: '导出台帐 CSV 不应有物料码列');
    expect(csv.contains('1704069127987680281'), false, reason: '导出内容不应出现物料码');
    expect(head.contains('物料'), true);
    expect(csv.contains('珍珠'), true);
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
