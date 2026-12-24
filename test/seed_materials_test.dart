import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:expiry_keeper/seed_materials.dart';
import 'package:expiry_keeper/store.dart';

void main() {
  test('内置物料清单：41 条、都是 19 位物料码、名称无首尾空格、分类齐全', () {
    expect(kSeedMaterials.length, 41);
    for (final e in kSeedMaterials) {
      expect(RegExp(r'^\d{19}$').hasMatch(e['code']!), true, reason: '${e['name']} 的码应为 19 位');
      expect(e['name']!.trim(), e['name']);
      expect(
        ['后厨物料', '前台物料'].contains(e['cat']),
        true,
        reason: '${e['name']} 应带默认分类（后厨物料/前台物料）',
      );
    }
    // 默认分类分布：后厨 12 / 前台 29
    expect(kSeedMaterials.where((e) => e['cat'] == '后厨物料').length, 12);
    expect(kSeedMaterials.where((e) => e['cat'] == '前台物料').length, 29);
    final pearl = kSeedMaterials.firstWhere((e) => e['name'] == '珍珠');
    expect(pearl['code'], '1704069127987680281');
    expect(pearl['cat'], '前台物料');
    final newnaic = kSeedMaterials.firstWhere((e) => e['name'] == '新奶C（含赤砂糖）');
    expect(newnaic['code'], '1704069127987780281');
    expect(newnaic['cat'], '后厨物料');
    // v1.26.0 新增原料抽查
    expect(kSeedMaterials.firstWhere((e) => e['name'] == '淡奶油')['code'], '1704069127987680380');
    expect(kSeedMaterials.firstWhere((e) => e['name'] == '淡奶油')['cat'], '后厨物料');
    expect(kSeedMaterials.firstWhere((e) => e['name'] == '干橙片（倒出）')['code'], '1704069127987780291');
    // 物料码唯一，不允许重复码
    expect(kSeedMaterials.map((e) => e['code']).toSet().length, kSeedMaterials.length);
  });

  test('首次安装：物料页灌入 41 个带物料码和默认分类的物料', () async {
    SharedPreferences.setMockInitialValues({});
    final s = Store();
    await s.load();
    expect(s.materials.length, 41);
    expect(s.materialByCode('1704069127987680281')?.name, '珍珠');
    expect(s.materialByCode('1704069127987680281')?.category, '前台物料');
    expect(s.materialByCode('1704069127987680380')?.category, '后厨物料');
    expect(s.materialByCode('1704069127987780281')?.name, '新奶C（含赤砂糖）');
    expect(s.materials.every((m) => m.materialCode.isNotEmpty), true);
    expect(s.materials.every((m) => m.category.isNotEmpty), true, reason: '新装用户默认都有分类');
  });

  test('老用户升级：同名无码的物料补码、其余新增、未分类的补默认分类且不覆盖用户分类', () async {
    SharedPreferences.setMockInitialValues({
      'expiry.initialized': true,
      'expiry.v1': jsonEncode({
        'materials': [
          {'id': 'm1', 'name': '牛奶', 'materialCode': '', 'templateNo': '085'},
          {'id': 'm2', 'name': '自建物料', 'materialCode': '111', 'templateNo': ''},
          {'id': 'm3', 'name': '新奶C（含赤砂糖）', 'materialCode': '', 'templateNo': ''},
          // 用户已自行调整过分类（与清单默认不同）→ 不能被覆盖
          {'id': 'm4', 'name': '淡奶油', 'materialCode': '1704069127987680380', 'category': '前台物料'},
        ],
        'records': [],
        'settings': {},
      }),
    });
    final s = Store();
    await s.load();
    // 牛奶、新奶C：同名无码 → 补上物料码；清单其余新增；自建物料保留
    expect(s.materials.length, 41 + 1);
    expect(s.materialByCode('1552537455106002945')?.name, '牛奶');
    expect(s.materialByCode('1552537455106002945')?.category, '前台物料', reason: '未分类的老物料补默认分类');
    expect(s.materialByCode('1704069127987780281')?.name, '新奶C（含赤砂糖）');
    expect(s.materialByCode('1704069127987780281')?.category, '后厨物料', reason: '未分类的老物料补默认分类');
    expect(s.materials.where((m) => m.name == '新奶C（含赤砂糖）').length, 1, reason: '同名不重复新增');
    expect(s.materialByCode('111')?.name, '自建物料');
    expect(s.materialByCode('1704069127987680380')?.category, '前台物料', reason: '用户自己设的分类不覆盖');
  });

  test('已存在同码物料：不重复添加', () async {
    SharedPreferences.setMockInitialValues({
      'expiry.initialized': true,
      'expiry.v1': jsonEncode({
        'materials': [
          {'id': 'm1', 'name': '珍珠', 'materialCode': '1704069127987680281'},
        ],
        'records': [],
        'settings': {},
      }),
    });
    final s = Store();
    await s.load();
    expect(s.materials.length, 41);
    expect(s.materials.where((m) => m.materialCode == '1704069127987680281').length, 1);
    expect(s.materialByCode('1704069127987680281')?.category, '前台物料', reason: '已有物料补默认分类');
  });
}
