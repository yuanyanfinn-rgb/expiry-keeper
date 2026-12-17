import 'package:flutter_test/flutter_test.dart';
import 'package:expiry_keeper/models.dart';

void main() {
  test('物料分类归整：只认后厨物料/前台物料，其余归未分类', () {
    expect(normalizeMaterialCategory('后厨物料'), kMaterialCatKitchen);
    expect(normalizeMaterialCategory('前台物料'), kMaterialCatFront);
    expect(normalizeMaterialCategory(' 前台物料 '), kMaterialCatFront);
    expect(normalizeMaterialCategory(''), kMaterialCatNone);
    expect(normalizeMaterialCategory(null), kMaterialCatNone);
    expect(normalizeMaterialCategory('旧版自定义类别'), kMaterialCatNone);
  });

  test('分类展示名：空串显示未分类', () {
    expect(materialCategoryLabel(''), '未分类');
    expect(materialCategoryLabel(null), '未分类');
    expect(materialCategoryLabel('随便'), '未分类');
    expect(materialCategoryLabel('后厨物料'), '后厨物料');
    expect(materialCategoryLabel('前台物料'), '前台物料');
  });

  test('旧数据反序列化：未知分类归到未分类；种子物料默认未分类', () {
    final old = MaterialItem.fromJson({'id': 'a', 'name': '珍珠', 'category': '旧类别'});
    expect(old.category, kMaterialCatNone);
    final kept = MaterialItem.fromJson({'id': 'b', 'name': '牛奶', 'category': '前台物料'});
    expect(kept.category, kMaterialCatFront);
    final plain = MaterialItem(id: 'c', name: '牛奶');
    expect(plain.category, kMaterialCatNone);
  });
}
