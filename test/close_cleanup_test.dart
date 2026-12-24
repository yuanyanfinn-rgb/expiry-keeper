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
        // 录入时间需早于清理时刻（打烊前录入），否则按「打烊后补录」保留
        scannedAt: DateTime(2026, 12, 17, 9, 0).millisecondsSinceEpoch,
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

  test('打烊清理（7:00 营业 / 21:00 打烊）：清到次日 7:00 前到期的在库物料，长期效期保留', () async {
    SharedPreferences.setMockInitialValues({});
    final s = Store();
    await s.load();
    expect(s.openH, 7);
    expect(s.closeH, 21);

    final at = DateTime(2026, 12, 17, 21, 0); // 打烊时刻，边界 = 2026-12-18 07:00
    s.records = [
      rec('tonight-23', DateTime(2026, 12, 17, 23, 0)), // 打烊后到期 → 清
      rec('tomorrow-06', DateTime(2026, 12, 18, 6, 0)), // 次晨营业前（<7:00）→ 清
      rec('tomorrow-07', DateTime(2026, 12, 18, 7, 0)), // 恰在营业开始时刻（已到期）→ 清
      rec('tomorrow-08', DateTime(2026, 12, 18, 8, 0)), // 明天营业中到期 → 留
      rec('long-3days', DateTime(2026, 12, 20, 15, 0)), // 解冻生椰乳 3 天效期 → 留
      rec('expired-yest', DateTime(2026, 12, 15, 10, 0)), // 早已过期 → 清
      rec('done-tonight', DateTime(2026, 12, 17, 23, 0), status: 'done'), // 已处理 → 不动
      // 打烊后（21:30）才补录的生鲜，即使当晚到期也属于下一天的库存 → 不清
      (rec('late-scan', DateTime(2026, 12, 17, 23, 30))
        ..scannedAt = DateTime(2026, 12, 17, 21, 30).millisecondsSinceEpoch),
    ];

    final cleared = s.cleanupAtClose(at);
    expect(cleared, 4);
    String st(String id) => s.records.firstWhere((r) => r.id == id).status;
    expect(st('tonight-23'), 'cleared', reason: '21:00 打烊、当天 23:00 到期 → 今日过期');
    expect(st('tomorrow-06'), 'cleared', reason: '次晨 7:00 营业前到期 → 一并清理');
    expect(st('tomorrow-07'), 'cleared');
    expect(st('expired-yest'), 'cleared');
    expect(st('tomorrow-08'), 'active', reason: '明天营业时间内到期 → 保留');
    expect(st('long-3days'), 'active', reason: '效期 3 天（解冻生椰乳）→ 保留');
    expect(st('done-tonight'), 'done', reason: '已处理记录不改');
    expect(st('late-scan'), 'active', reason: '打烊后补录的不能按这次打烊误清');
    expect(s.records.length, 8, reason: '归档不物理删除，历史物料仍可查');
  });

  test('营业时间内显式清理：只清已过期的，不碰当天晚些时候到期的', () async {
    SharedPreferences.setMockInitialValues({});
    final s = Store();
    await s.load();
    final at = DateTime(2026, 12, 17, 10, 0); // 营业中
    s.records = [
      rec('expired-am', DateTime(2026, 12, 17, 8, 0)), // 已过期 → 清
      rec('tonight', DateTime(2026, 12, 17, 23, 0)), // 今晚 → 留（等打烊）
    ];
    final cleared = s.cleanupAtClose(at);
    expect(cleared, 1);
    expect(s.records.firstWhere((r) => r.id == 'expired-am').status, 'cleared');
    expect(s.records.firstWhere((r) => r.id == 'tonight').status, 'active');
  });

  test('历史物料：按录入日期 / 按效期日期筛选当天所有记录（含已打烊清理）', () async {
    SharedPreferences.setMockInitialValues({});
    final s = Store();
    await s.load();
    ExpiryRecord at(String id, DateTime scanned, DateTime expire, {String status = 'active'}) {
      final r = rec(id, expire, status: status);
      r.scannedAt = scanned.millisecondsSinceEpoch;
      return r;
    }

    s.records = [
      at('a', DateTime(2026, 12, 16, 9, 0), DateTime(2026, 12, 17, 23, 0), status: 'cleared'),
      at('b', DateTime(2026, 12, 16, 15, 0), DateTime(2026, 12, 18, 8, 0)),
      at('c', DateTime(2026, 12, 17, 9, 0), DateTime(2026, 12, 17, 20, 0)),
    ];

    final byScan16 = s.historyOf(DateTime(2026, 12, 16));
    expect(byScan16.map((r) => r.id).toList()..sort(), ['a', 'b']);
    final byExpire17 = s.historyOf(DateTime(2026, 12, 17), byExpire: true);
    expect(byExpire17.map((r) => r.id).toList()..sort(), ['a', 'c'], reason: '含打烊清理的记录');
    expect(s.historyOf(DateTime(2026, 12, 20)).isEmpty, true);
  });

  test('打烊时间默认 21:00，修改后持久化', () async {
    SharedPreferences.setMockInitialValues({});
    final s = Store();
    await s.load();
    expect(s.closeH, 21);
    expect(s.closeM, 0);
    s.closeH = 22;
    s.closeM = 30;
    s.openH = 8;
    s.openM = 15;
    await s.save();

    final s2 = Store();
    await s2.load();
    expect(s2.closeH, 22);
    expect(s2.closeM, 30);
    expect(s2.openH, 8);
    expect(s2.openM, 15);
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

  test('补清理：打烊闹钟没送达时，下次打开补清最近一次打烊应清的记录，且同一轮只补一次', () async {
    SharedPreferences.setMockInitialValues({});
    final s = Store();
    await s.load();
    ExpiryRecord mk(String id, DateTime scanned, DateTime expire) {
      final r = rec(id, expire);
      r.scannedAt = scanned.millisecondsSinceEpoch;
      return r;
    }

    s.records = [
      mk('after-close-tonight', DateTime(2026, 12, 17, 12, 0), DateTime(2026, 12, 17, 23, 0)), // 打烊后到期 → 应清
      mk('before-open', DateTime(2026, 12, 17, 12, 0), DateTime(2026, 12, 18, 6, 30)), // 次晨营业前 → 应清
      mk('late-scan', DateTime(2026, 12, 17, 22, 0), DateTime(2026, 12, 18, 6, 30)), // 打烊后补录 → 保留
      mk('tomorrow-8', DateTime(2026, 12, 17, 12, 0), DateTime(2026, 12, 18, 8, 0)), // 营业中到期 → 保留
    ];
    final now = DateTime(2026, 12, 18, 9, 0); // 次日营业时间内打开 App
    expect(s.catchUpMissedClose(now), 2);
    String st(String id) => s.records.firstWhere((r) => r.id == id).status;
    expect(st('after-close-tonight'), 'cleared');
    expect(st('before-open'), 'cleared');
    expect(st('late-scan'), 'active', reason: '打烊后补录的不属于这次打烊');
    expect(st('tomorrow-8'), 'active', reason: '明早营业中到期，打烊时不清');
    expect(s.lastCloseCleanupMs, DateTime(2026, 12, 17, 21, 0).millisecondsSinceEpoch);

    // 同一轮打烊已经补过：手动恢复为在库的记录不再被再次清掉
    s.restoreActive(s.records.firstWhere((r) => r.id == 'after-close-tonight'));
    expect(s.catchUpMissedClose(now), 0);
    expect(st('after-close-tonight'), 'active');
  });

  test('删除记录：打烊清理 / 已处理 / 在库记录都能物理删除并落盘', () async {
    SharedPreferences.setMockInitialValues({});
    final s = Store();
    await s.load();
    s.records = [
      rec('a', DateTime(2026, 12, 17, 23, 0), status: 'cleared'),
      rec('b', DateTime(2026, 12, 17, 23, 0), status: 'done'),
      rec('c', DateTime(2026, 12, 18, 23, 0)),
    ];
    await s.deleteRecord('a');
    expect(s.records.map((r) => r.id).toList(), ['b', 'c']);

    final s2 = Store();
    await s2.load();
    expect(s2.records.map((r) => r.id).toList(), ['b', 'c'], reason: '删除已落盘');
  });
}
