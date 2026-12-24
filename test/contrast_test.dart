import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';

import 'package:expiry_keeper/ui/tokens.dart';

/// WCAG 2.x 相对亮度与对比度
double _lin(double c) => c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

double _lum(Color c) => 0.2126 * _lin(c.r) + 0.7152 * _lin(c.g) + 0.0722 * _lin(c.b);

double contrast(Color a, Color b) {
  final la = _lum(a), lb = _lum(b);
  final hi = math.max(la, lb), lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  const white = Color(0xFFFFFFFF);
  const cardDark = Color(0xFF1B1D21);

  test('浅色主题：文字与状态色均满足 WCAG AA（≥4.5:1）', () {
    final pairs = <String, List<Color>>{
      '正文 / 白': [AppColors.textLight, white],
      '正文 / 页面灰': [AppColors.textLight, AppColors.pageLight],
      '次要文字 / 白': [AppColors.text2Light, white],
      '次要文字 / 页面灰': [AppColors.text2Light, AppColors.pageLight],
      '脚注 / 页面灰': [AppColors.text3Light, AppColors.pageLight],
      '品牌蓝底白字': [white, AppColors.brandLight],
      '已过期白字': [white, AppStatus.expired],
      '临期白字': [white, AppStatus.urgent],
      '近效白字': [white, AppStatus.soon],
      '正常白字': [white, AppStatus.ok],
    };
    pairs.forEach((name, p) {
      final cr = contrast(p[0], p[1]);
      expect(cr, greaterThanOrEqualTo(4.5), reason: '$name 对比度 ${cr.toStringAsFixed(2)}:1 低于 4.5:1');
    });
    // 状态色作为文字放在白底上也必须可读
    for (final entry in {
      '已过期': AppStatus.expired,
      '临期': AppStatus.urgent,
      '近效': AppStatus.soon,
      '正常': AppStatus.ok,
    }.entries) {
      final cr = contrast(entry.value, white);
      expect(cr, greaterThanOrEqualTo(4.5), reason: '${entry.key}文字 / 白 对比度 ${cr.toStringAsFixed(2)}:1');
    }
  });

  test('深色主题：文字与状态色均满足 WCAG AA（≥4.5:1）', () {
    final pairs = <String, List<Color>>{
      '正文 / 卡片': [AppColors.textDark, cardDark],
      '次要文字 / 卡片': [AppColors.text2Dark, cardDark],
      '脚注 / 卡片': [AppColors.text3Dark, cardDark],
      '脚注 / 深色页面底': [AppColors.text3Dark, AppColors.pageDark],
      '深色品牌蓝 / 卡片': [AppColors.brandDark, cardDark],
    };
    pairs.forEach((name, p) {
      final cr = contrast(p[0], p[1]);
      expect(cr, greaterThanOrEqualTo(4.5), reason: '$name 对比度 ${cr.toStringAsFixed(2)}:1 低于 4.5:1');
    });
    for (final entry in {
      '已过期': AppStatus.expired,
      '临期': AppStatus.urgent,
      '近效': AppStatus.soon,
      '正常': AppStatus.ok,
    }.entries) {
      final dark = AppColors.darkStatus(entry.value);
      final cr = contrast(dark, cardDark);
      expect(cr, greaterThanOrEqualTo(4.5), reason: '深色${entry.key} / 卡片 对比度 ${cr.toStringAsFixed(2)}:1');
    }
  });

  test('近效状态色与品牌操作蓝明显区分（不共用蓝色语义）', () {
    final d = contrast(AppStatus.soon, AppColors.brandLight);
    // 两者色相不同（靛蓝 vs 品牌蓝），且对比明显
    expect(d, greaterThan(1.4));
  });
}
