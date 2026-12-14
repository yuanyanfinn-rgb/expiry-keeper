import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:expiry_keeper/models.dart';
import 'package:expiry_keeper/store.dart';

void main() {
  test('删除物料后，重建 Store（等价于重启 App）不应恢复', () async {
    SharedPreferences.setMockInitialValues({});
    final s1 = Store();
    await s1.load();
    expect(s1.materials.length, greaterThan(0));

    final target = s1.materials.first;
    final targetId = target.id;
    s1.deleteMaterial(targetId);
    await Future<void>.delayed(const Duration(milliseconds: 120));

    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString('expiry.v1') ?? '';
    expect(raw.contains(targetId), false, reason: '磁盘里不该还留着这个物料 id');

    final s2 = Store();
    await s2.load();
    expect(s2.materials.any((m) => m.id == targetId), false,
        reason: '重启后不该再出现被删的物料');
  });

  test('把物料全部删空后重启，不应重新灌入预置物料', () async {
    SharedPreferences.setMockInitialValues({});
    final s1 = Store();
    await s1.load();
    for (final m in s1.materials.toList()) {
      s1.deleteMaterial(m.id);
    }
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(s1.materials.isEmpty, true);

    final s2 = Store();
    await s2.load();
    expect(s2.materials.isEmpty, true,
        reason: '用户删空是明确意图，重启不该重新 seed');
  });

  bindTests();
}

// 追加：建档后旧记录自动认领
void bindTests() {
  test('建档后，此前「未建档」入账的记录自动归到物料下', () async {
    SharedPreferences.setMockInitialValues({});
    final s = Store();
    await s.load();

    final code = ParsedCode(
      ok: true,
      raw: 'x*2*26-12-20 10:00*1*999',
      codeId: 'c-999',
      expireAt: DateTime.now().add(const Duration(days: 3)).millisecondsSinceEpoch,
      qty: 1,
      templateNo: '999',
    );
    await s.addScannedRecords([code]);
    final rec = s.records.firstWhere((r) => r.templateNo == '999');
    expect(rec.materialId, '', reason: '未建档时应无物料关联');
    expect(rec.materialName.contains('未建档'), true);

    final m = s.newMaterial()..name = '测试物料999';
    m.templateNo = '999';
    await s.upsertMaterial(m);

    final rec2 = s.records.firstWhere((r) => r.templateNo == '999');
    expect(rec2.materialId, m.id, reason: '建档后应自动挂到新物料');
    expect(rec2.materialName, '测试物料999');
  });
}
