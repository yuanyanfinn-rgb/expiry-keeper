import 'package:flutter/material.dart';

/// 设计令牌：颜色 / 字体 / 圆角（Apple HIG 对齐）
/// 对比度（WCAG AA，实测）：
/// - 浅色：text #14181F / 白 17.8:1，text2 #5C6370 / 白 6.05:1，text3 #636B78 / 页面灰 #F2F3F5 4.84:1
/// - 深色：text #F3F4F6 / 卡片 #1B1D21 15.3:1，text2 8.25:1，text3 5.59:1
/// - 状态色：已过期 #C0301F 5.7:1、临期 #B45309 5.0:1、近效 #4338CA 7.9:1、正常 #187A43 5.4:1（对白底与白字均 ≥4.5）
///   近效用靛蓝而非品牌蓝，避免「蓝色」同时表示可操作与状态
class AppColors {
  AppColors._();

  static bool isDark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;

  static const Color brandLight = Color(0xFF1A6DD6);
  static const Color textLight = Color(0xFF14181F);
  static const Color textDark = Color(0xFFF3F4F6);
  static const Color text2Light = Color(0xFF5C6370);
  static const Color text2Dark = Color(0xFFAEB6C2);
  static const Color text3Light = Color(0xFF636B78);
  static const Color text3Dark = Color(0xFF8D95A3);
  static const Color brandDark = Color(0xFF4C8DF0);
  static const Color pageLight = Color(0xFFF2F3F5);
  static const Color pageDark = Color(0xFF0F1114);

  static Color page(BuildContext c) => isDark(c) ? pageDark : pageLight;
  static Color card(BuildContext c) => isDark(c) ? const Color(0xFF1B1D21) : Colors.white;
  static Color field(BuildContext c) => isDark(c) ? const Color(0xFF26292F) : const Color(0xFFF2F3F5);
  static Color dialog(BuildContext c) => isDark(c) ? const Color(0xFF1E2126) : Colors.white;
  static Color line(BuildContext c) =>
      isDark(c) ? Colors.white.withValues(alpha: 0.10) : Colors.black.withValues(alpha: 0.08);
  static Color shadow(BuildContext c) => Colors.black.withValues(alpha: isDark(c) ? 0.55 : 0.16);

  static Color text(BuildContext c) => isDark(c) ? textDark : textLight;
  static Color text2(BuildContext c) => isDark(c) ? text2Dark : text2Light;
  static Color text3(BuildContext c) => isDark(c) ? text3Dark : text3Light;
  static Color brand(BuildContext c) => isDark(c) ? brandDark : brandLight;

  static const Color scrim = Color(0x73000000);

  /// 状态色（浅色底值）：作为文字 / 填充时对白底白字均满足 AA
  static const Map<int, Color> _darkStatus = {
    0xFFC0301F: Color(0xFFFF8A7A),
    0xFFB45309: Color(0xFFFFB454),
    0xFF4338CA: Color(0xFFA5B4FC),
    0xFF187A43: Color(0xFF6CC98F),
  };

  /// 状态色的深色模式变体（提亮，保证深底上可读）
  static Color darkStatus(Color light) =>
      _darkStatus[light.toARGB32()] ?? Color.lerp(light, Colors.white, 0.35)!;

  /// 状态色在当前外观下的「前景色」：深色模式自动提亮，保证深底上可读
  static Color status(BuildContext c, Color light) => isDark(c) ? darkStatus(light) : light;

  /// 状态色的淡底色（首页提醒条 / 倒计时角标底）
  static Color statusTint(BuildContext c, Color light) {
    final s = status(c, light);
    return isDark(c) ? s.withValues(alpha: 0.18) : Color.lerp(light, Colors.white, 0.90)!;
  }
}

/// 语义状态色（浅色基准值；界面里请用 [AppColors.status] 取当前外观下的值）
class AppStatus {
  AppStatus._();
  static const Color expired = Color(0xFFC0301F);
  static const Color urgent = Color(0xFFB45309);
  static const Color soon = Color(0xFF4338CA);
  static const Color ok = Color(0xFF187A43);
}

class AppRadius {
  AppRadius._();
  static const double card = 16;
  static const double field = 12;
  static const double dialog = 26;
  static const double pill = 999;
}

/// 字号阶梯（HIG：正文默认 17/15，最小 11；这里正文 15、说明 13、脚注 12，去掉 10/11 的细字）
class AppText {
  AppText._();
  static const TextStyle largeTitle =
      TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.2, height: 1.2);
  static const TextStyle title =
      TextStyle(fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: -0.1, height: 1.25);
  static const TextStyle dialogTitle =
      TextStyle(fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: -0.1, height: 1.25);
  static const TextStyle body = TextStyle(fontSize: 15, height: 1.35);
  static const TextStyle bodyStrong =
      TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3);
  static const TextStyle sub = TextStyle(fontSize: 13, height: 1.35);
  static const TextStyle subStrong =
      TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3);
  static const TextStyle caption = TextStyle(fontSize: 12, height: 1.3);
}
