import 'package:flutter_test/flutter_test.dart';

import 'package:expiry_keeper/models.dart';

void main() {
  ExpiryRecord rec(String id, DateTime expire, {String status = 'active'}) => ExpiryRecord(
        id: id,
        raw: 'raw-$id',
        codeId: '1704069127987680281',
        expireAt: expire.millisecondsSinceEpoch,
        materialName: '物料$id',
        scannedAt: DateTime.now().millisecondsSinceEpoch,
        status: status,
      );

  final now = DateTime(2026, 12, 17, 20, 0).millisecondsSinceEpoch;

  test('隔天到期导出：只含 (24h, 3d] 窗口内的在库记录，24 小时内那档不导', () {
    final list = [
      rec('r-expired', DateTime(2026, 12, 17, 10, 0)), // 已过期 → 不含
      rec('r-2h', DateTime(2026, 12, 17, 22, 0)), // 2 小时内（24h 档）→ 不含
      rec('r-26h', DateTime(2026, 12, 18, 22, 0)), // 26 小时后 → 含
      rec('r-2d', DateTime(2026, 12, 19, 8, 0)), // 1 天 12 小时后 → 含
      rec('r-5d', DateTime(2026, 12, 22, 20, 0)), // 5 天后 → 不含
      rec('r-done', DateTime(2026, 12, 18, 8, 0), status: 'done'), // 已处理 → 不含
    ];
    final got = filterExpiringWithin(list, fromHours: 24, hours: 72, now: now);
    expect(got.map((r) => r.id).toList(), ['r-26h', 'r-2d']);
  });

  test('隔天到期导出：边界——24h 边界含在内侧、72h 边界含在内侧', () {
    final list = [
      rec('edge-24h', DateTime.fromMillisecondsSinceEpoch(now + 24 * 3600000)), // 恰 24h → 是 24h 档内侧 → 不含
      rec('edge-24h-plus', DateTime.fromMillisecondsSinceEpoch(now + 24 * 3600000 + 1)), // 刚过 24h → 含
      rec('edge-72h', DateTime.fromMillisecondsSinceEpoch(now + 72 * 3600000)), // 恰 72h → 含
      rec('edge-72h-out', DateTime.fromMillisecondsSinceEpoch(now + 72 * 3600000 + 1)), // 超 72h → 不含
    ];
    final got = filterExpiringWithin(list, fromHours: 24, hours: 72, now: now);
    expect(got.map((r) => r.id).toList(), ['edge-24h-plus', 'edge-72h']);
  });

  test('隔天到期导出：fromHours 缺省 0 时含全部未来到期（含 24h 档）', () {
    final list = [
      rec('r-2h', DateTime(2026, 12, 17, 22, 0)),
      rec('r-2d', DateTime(2026, 12, 19, 8, 0)),
      rec('r-5d', DateTime(2026, 12, 22, 20, 0)),
    ];
    final got = filterExpiringWithin(list, hours: 72, now: now);
    expect(got.map((r) => r.id).toList(), ['r-2h', 'r-2d']);
  });
}
