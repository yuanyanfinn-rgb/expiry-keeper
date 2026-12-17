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

  test('隔天到期导出：只含 N 小时内到期的在库记录', () {
    final list = [
      rec('r-expired', DateTime(2026, 12, 17, 10, 0)), // 已过期 → 不含
      rec('r-2h', DateTime(2026, 12, 17, 22, 0)), // 2 小时内 → 含
      rec('r-2d', DateTime(2026, 12, 19, 8, 0)), // 1 天 12 小时后 → 含
      rec('r-5d', DateTime(2026, 12, 22, 20, 0)), // 5 天后 → 不含
      rec('r-done', DateTime(2026, 12, 18, 8, 0), status: 'done'), // 已处理 → 不含
    ];
    final got = filterExpiringWithin(list, hours: 72, now: now);
    expect(got.map((r) => r.id).toList(), ['r-2h', 'r-2d']);
  });

  test('隔天到期导出：边界——恰好在窗口内的含、过一秒窗口的不含', () {
    final list = [
      rec('edge-in', DateTime.fromMillisecondsSinceEpoch(now + 72 * 3600000)),
      rec('edge-out', DateTime.fromMillisecondsSinceEpoch(now + 72 * 3600000 + 1)),
    ];
    final got = filterExpiringWithin(list, hours: 72, now: now);
    expect(got.map((r) => r.id).toList(), ['edge-in']);
  });

  test('隔天到期导出：窗口小时数可调（warn1 = 24）', () {
    final list = [
      rec('r-2h', DateTime(2026, 12, 17, 22, 0)),
      rec('r-2d', DateTime(2026, 12, 19, 8, 0)),
    ];
    final got = filterExpiringWithin(list, hours: 24, now: now);
    expect(got.map((r) => r.id).toList(), ['r-2h']);
  });
}
