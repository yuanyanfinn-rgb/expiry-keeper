import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:expiry_keeper/models.dart';
import 'package:expiry_keeper/store.dart';

void main() {
  test('解析：第 1 段是物料码、第 5 段是模板号', () {
    final p = parseCode('1704069127987780281*2*26-12-19 05:40*1*085');
    expect(p.ok, true);
    expect(p.codeId, '1704069127987780281', reason: '第 1 段 = 物料码');
    expect(p.templateNo, '085', reason: '第 5 段 = 模板号（仅信息）');
    expect(p.qty, 1);
    final d = DateTime.fromMillisecondsSinceEpoch(p.expireAt);
    expect([d.year, d.month, d.day, d.hour, d.minute], [2026, 12, 19, 5, 40]);
  });

  test('按物料码认物（第 1 段），不再按模板号', () async {
    SharedPreferences.setMockInitialValues({});
    final s = Store();
    await s.load();
    final m = s.newMaterial()..name = '新奶C（含赤砂糖）';
    m.materialCode = '1704069127987780281';
    await s.upsertMaterial(m);

    expect(s.materialByCode('1704069127987780281')?.name, '新奶C（含赤砂糖）');
    expect(s.materialByCode('085'), null, reason: '模板号不是认物键');
  });

  test('同物料码不同效期的两张标签：都入账、不算重复', () async {
    SharedPreferences.setMockInitialValues({});
    final s = Store();
    await s.load();
    final m = s.newMaterial()..name = '新奶C（含赤砂糖）';
    m.materialCode = '1704069127987780281';
    await s.upsertMaterial(m);

    final a = parseCode('1704069127987780281*2*26-12-19 05:40*1*085');
    final b = parseCode('1704069127987780281*2*26-12-22 05:40*1*085');
    await s.addScannedRecords([a, b]);

    expect(s.records.where((r) => r.codeId == '1704069127987780281').length, 2);
    expect(s.records.where((r) => r.codeId == '1704069127987780281').every((r) => r.materialName == '新奶C（含赤砂糖）'), true);
    expect(s.findDupRaw(a.raw) != null, true, reason: '同整串才算重复');
    expect(s.findDupRaw(b.raw) != null, true);
    expect(s.findDupRaw('x-not-exist'), null);
  });
}
