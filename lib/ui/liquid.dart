import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' as ui;

import 'liquid_shader.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

/// 液态玻璃（Liquid Glass）风格的共用组件与动效
/// - LiquidGlass / LiquidButton / LiquidIconButton / LiquidFab / LiquidChip
/// - FadeStack：页面切换淡入 + 轻微位移（保留各页 State）
/// - EnterTransition：列表项/卡片入场（stagger）
/// - CountUp：数字滚动

enum LiquidTone { primary, neutral, danger, success, warn }

Color liquidToneColor(LiquidTone t) {
  switch (t) {
    case LiquidTone.primary:
      return const Color(0xFF1A6DD6);
    case LiquidTone.success:
      return const Color(0xFF187A43);
    case LiquidTone.danger:
      return const Color(0xFFC0301F);
    case LiquidTone.warn:
      return const Color(0xFFB45309);
    case LiquidTone.neutral:
      return const Color(0xFF8A93A6);
  }
}

/// 玻璃质感的面（渐变 + 顶部镜面高光 + 底部折射 + 边缘亮线 + 柔和投影）
class LiquidGlass extends StatelessWidget {
  const LiquidGlass({
    super.key,
    required this.child,
    this.tone = LiquidTone.neutral,
    this.color,
    this.radius = 18,
    this.padding = const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
    this.compact = false,
    this.pressed = false,
    this.shadow = true,
    this.blur = 16,
    this.iosNative = false,
  });

  final Widget child;
  final LiquidTone tone;
  final Color? color;
  final double radius;
  final EdgeInsets padding;
  final bool compact;
  final bool pressed;
  final bool shadow;

  /// 背景模糊强度（Apple Liquid Glass：底下的内容要透进来、被柔化提亮）
  final double blur;

  /// iOS 26+ 是否使用苹果官方 Liquid Glass（原生 SwiftUI glassEffect 平台视图）。
  /// 目前只给常驻外框（底部导航胶囊、中间扫码 FAB）开启；页面内的玻璃控件保持自绘，
  /// 避免 Flutter 平台视图混合合成与 FadeStack/弹窗叠层互相干扰。
  final bool iosNative;

  @override
  Widget build(BuildContext context) {
    final base = color ?? liquidToneColor(tone);
    final isNeutral = tone == LiquidTone.neutral && color == null;
    final br = BorderRadius.circular(radius);
    final dark = Theme.of(context).brightness == Brightness.dark;
    // 深色下高光/镜面整体减弱：否则多层白色高光叠加会把中性玻璃抬成亮银色，白字压上去反而看不清
    final spec = dark ? 0.20 : 1.0;
    // 中性玻璃：浅色下深字、深色下浅字；有色玻璃白字（底色提浓到 92%+ 以保证 ≥4.5:1 对比）
    final fg = isNeutral ? (dark ? const Color(0xFFF3F4F6) : const Color(0xFF1B2430)) : Colors.white;

    final fillTop = isNeutral
        ? Colors.white.withValues(alpha: dark ? 0.10 : 0.28)
        : Color.lerp(base, Colors.white, 0.08)!.withValues(alpha: 0.94);
    final fillBottom = isNeutral
        ? Colors.white.withValues(alpha: dark ? 0.05 : 0.12)
        : Color.lerp(base, Colors.black, 0.12)!.withValues(alpha: 0.92);

    // 系统开启「提高对比度」：玻璃退化为不透明实底 + 清晰描边（HIG：Increase Contrast 要有更强的填充与边界）
    final highContrast = MediaQuery.maybeOf(context)?.highContrast ?? false;
    if (highContrast) {
      final solidBg = isNeutral ? (dark ? const Color(0xFF2C3038) : Colors.white) : base;
      final solidBorder = isNeutral
          ? (dark ? Colors.white.withValues(alpha: 0.72) : Colors.black.withValues(alpha: 0.55))
          : Colors.white.withValues(alpha: 0.85);
      return _GlassIntrinsicBox(
        child: AnimatedScale(
          scale: pressed ? 0.955 : 1.0,
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOut,
          child: Container(
            decoration: BoxDecoration(
              color: solidBg,
              borderRadius: br,
              border: Border.all(color: solidBorder, width: 1.5),
            ),
            padding: padding,
            child: DefaultTextStyle(
              style: TextStyle(
                color: fg,
                fontWeight: FontWeight.w600,
                fontSize: compact ? 13 : 15,
                letterSpacing: 0.2,
                decoration: TextDecoration.none,
              ),
              child: IconTheme(
                data: IconThemeData(color: fg, size: compact ? 16 : 18),
                child: child,
              ),
            ),
          ),
        ),
      );
    }

    // iOS 26+：改用苹果官方 Liquid Glass（SwiftUI glassEffect 原生材质），
    // 内容仍由 Flutter 子树画在材质上方；Android / iOS 26 以下保持自绘玻璃不变。
    if (_iosNativeGlass && iosNative) {
      final tintArgb = isNeutral ? null : base.toARGB32();
      return _GlassIntrinsicBox(
        child: AnimatedScale(
          scale: pressed ? 0.955 : 1.0,
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOut,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: _IosGlassMaterial(tint: tintArgb, radius: radius),
              ),
              Padding(
                padding: padding,
                child: DefaultTextStyle(
                  style: TextStyle(
                    color: fg,
                    fontWeight: FontWeight.w600,
                    fontSize: compact ? 13 : 15,
                    letterSpacing: 0.2,
                    decoration: TextDecoration.none,
                    // 有色玻璃上的白字加一点投影保证可读（中性玻璃深字不需要）
                    shadows: isNeutral
                        ? null
                        : const [Shadow(color: Color(0x66000000), blurRadius: 6, offset: Offset(0, 1))],
                  ),
                  child: IconTheme(
                    data: IconThemeData(color: fg, size: compact ? 16 : 18),
                    child: child,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return _GlassIntrinsicBox(child: LayoutBuilder(builder: (context, constraints) {
      // 用组件实际尺寸推算「圆角 / 短边」比例（GLSL 折射用）
      final mw = constraints.maxWidth.isFinite ? constraints.maxWidth : 160.0;
      final mh = constraints.maxHeight.isFinite ? constraints.maxHeight : 48.0;
      final minSide = mw < mh ? mw : mh;
      final rRatio = (radius / (minSide <= 0 ? 1.0 : minSide)).clamp(0.0, 0.5);
      // Impeller: GLSL 折射 + 外层原生模糊（先弯后糊，玻璃后内容变雾不压字）
      // Skia / 测试环境: 回退「饱和 + 模糊」
      final shaderFilter = makeLiquidFilter(strength: 0.38, radiusRatio: rRatio, zoom: 1.04);
      final glassFilter = shaderFilter != null
          ? ui.ImageFilter.compose(
              outer: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
              inner: shaderFilter,
            )
          : ui.ImageFilter.compose(
              outer: _saturation(1.55),
              inner: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
            );
      final body = ClipRRect(
        borderRadius: br,
        child: BackdropFilter(
          filter: glassFilter,
          child: Stack(
          alignment: Alignment.center,
          children: [
            // 半透明底色（带 tone 的染色玻璃）
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [fillTop, fillBottom],
                  ),
                ),
              ),
            ),
            // 透镜高光：左上球形光斑（模拟厚玻璃的聚焦）
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(-0.55, -0.95),
                      radius: 1.9,
                      colors: [
                        Colors.white.withValues(alpha: (isNeutral ? 0.66 : 0.44) * spec),
                        Colors.white.withValues(alpha: 0),
                      ],
                      stops: const [0, 0.62],
                    ),
                  ),
                ),
              ),
            ),
            // 顶部镜面亮带
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: compact ? 12 : 18,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.white.withValues(alpha: (isNeutral ? 0.74 : 0.46) * spec),
                        Colors.white.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // 底部折射反光
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              height: 8,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [
                        Colors.white.withValues(alpha: (isNeutral ? 0.30 : 0.22) * spec),
                        Colors.white.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // 折射亮环：左上强高光弧 → 右下弱反光
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _RimPainter(radius: radius, soft: !isNeutral, dim: dark),
                ),
              ),
            ),
            Padding(
              padding: padding,
              child: DefaultTextStyle(
                style: TextStyle(
                  color: fg,
                  fontWeight: FontWeight.w600,
                  fontSize: compact ? 13 : 15,
                  letterSpacing: 0.2,
                  decoration: TextDecoration.none,
                  // 有色玻璃变薄后，白字加一点投影保证可读（中性玻璃深字不需要）
                  shadows: isNeutral
                      ? null
                      : const [Shadow(color: Color(0x66000000), blurRadius: 6, offset: Offset(0, 1))],
                ),
                child: IconTheme(
                  data: IconThemeData(color: fg, size: compact ? 16 : 18),
                  child: child,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return AnimatedScale(
      scale: pressed ? 0.955 : 1.0,
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOut,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: br,
          boxShadow: shadow
              ? [
                  // 投影要小：大了会被玻璃的 blur 采样成“云斑/脏块”；深色下不要彩色光晕
                  BoxShadow(
                    color: dark
                        ? Colors.black.withValues(alpha: 0.42)
                        : base.withValues(alpha: isNeutral ? 0.09 : 0.20),
                    blurRadius: 12,
                    offset: const Offset(0, 5),
                    spreadRadius: -6,
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(alpha: dark ? 0.25 : 0.04),
                    blurRadius: 2,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: body,
      ),
    );
    }));
  }
}

/// 玻璃材质增强：饱和度矩阵
ui.ColorFilter _saturation(double s) {
  final inv = 1.0 - s;
  const r = 0.2126, g = 0.7152, b = 0.0722;
  return ui.ColorFilter.matrix(<double>[
    r * inv + s, g * inv, b * inv, 0, 0,
    r * inv, g * inv + s, b * inv, 0, 0,
    r * inv, g * inv, b * inv + s, 0, 0,
    0, 0, 0, 1, 0,
  ]);
}

/// 折射亮环：环形扫掠渐变描边（左上亮弧、右下弱反光）
class _RimPainter extends CustomPainter {
  _RimPainter({required this.radius, this.soft = false, this.dim = false});

  final double radius;
  final bool soft;

  /// 深色模式：亮环减弱，避免中性玻璃边缘泛白
  final bool dim;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.8),
      Radius.circular(radius),
    );
    final k = dim ? 0.28 : 1.0;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..shader = SweepGradient(
        startAngle: -2.5,
        endAngle: 3.8,
        colors: [
          Colors.white.withValues(alpha: (soft ? 0.85 : 0.95) * k),
          Colors.white.withValues(alpha: 0.10 * k),
          Colors.white.withValues(alpha: 0.40 * k),
          Colors.white.withValues(alpha: 0.06 * k),
          Colors.white.withValues(alpha: (soft ? 0.85 : 0.95) * k),
        ],
        stops: const [0, 0.30, 0.50, 0.72, 1],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _RimPainter old) =>
      old.radius != radius || old.soft != soft || old.dim != dim;
}

/// 液态玻璃主按钮（press 弹性缩放 + 高光）
class LiquidButton extends StatefulWidget {
  const LiquidButton({
    super.key,
    required this.label,
    this.onTap,
    this.icon,
    this.tone = LiquidTone.primary,
    this.color,
    this.compact = false,
    this.expand = true,
    this.radius = 16,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final LiquidTone tone;
  final Color? color;
  final bool compact;
  final bool expand;
  final double radius;

  @override
  State<LiquidButton> createState() => _LiquidButtonState();
}

class _LiquidButtonState extends State<LiquidButton> {
  bool _down = false;

  void _set(bool v) {
    if (mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final content = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.icon != null) ...[Icon(widget.icon), const SizedBox(width: 6)],
        Text(widget.label),
      ],
    );
    final glass = LiquidGlass(
      tone: widget.tone,
      color: widget.color,
      compact: widget.compact,
      radius: widget.radius,
      pressed: _down,
      iosNative: true,
      padding: widget.compact
          ? const EdgeInsets.symmetric(horizontal: 14, vertical: 9)
          : const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
      child: content,
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null ? null : (_) => _set(true),
      onTapUp: widget.onTap == null ? null : (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: widget.onTap,
      child: widget.expand ? SizedBox(width: double.infinity, child: glass) : glass,
    );
  }
}

/// 液态玻璃圆形图标按钮（AppBar 操作等）
class LiquidIconButton extends StatefulWidget {
  const LiquidIconButton({
    super.key,
    required this.icon,
    this.onTap,
    this.tooltip,
    this.tone = LiquidTone.neutral,
    this.size = 44,
    this.iconSize = 20,
    this.iconColor,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final LiquidTone tone;
  final double size;
  final double iconSize;

  /// 图标颜色；默认：中性玻璃用主蓝、有色玻璃用白色
  final Color? iconColor;

  @override
  State<LiquidIconButton> createState() => _LiquidIconButtonState();
}

class _LiquidIconButtonState extends State<LiquidIconButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    Widget w = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: LiquidGlass(
        tone: widget.tone,
        compact: true,
        radius: widget.size / 2,
        pressed: _down,
        padding: EdgeInsets.zero,
        iosNative: true,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Center(
            child: Icon(
              widget.icon,
              size: widget.iconSize,
              color: widget.iconColor ??
                  (widget.tone == LiquidTone.neutral ? glassIconColor(context) : Colors.white),
            ),
          ),
        ),
      ),
    );
    if (widget.tooltip != null) {
      w = Tooltip(message: widget.tooltip!, child: w);
    }
    return w;
  }
}

/// 液态玻璃大圆 FAB（首页底部扫码）
class LiquidFab extends StatefulWidget {
  const LiquidFab({super.key, required this.icon, this.onTap, this.tooltip});

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  State<LiquidFab> createState() => _LiquidFabState();
}

class _LiquidFabState extends State<LiquidFab> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    Widget w = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: LiquidGlass(
        tone: LiquidTone.primary,
        radius: 30,
        pressed: _down,
        padding: EdgeInsets.zero,
        iosNative: true,
        child: SizedBox(
          width: 58,
          height: 58,
          child: Center(child: Icon(widget.icon, size: 26)),
        ),
      ),
    );
    if (widget.tooltip != null) {
      w = Tooltip(message: widget.tooltip!, child: w);
    }
    return w;
  }
}

/// 液态玻璃胶囊（时长选择 / 台帐筛选）
class LiquidChip extends StatefulWidget {
  const LiquidChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  State<LiquidChip> createState() => _LiquidChipState();
}

class _LiquidChipState extends State<LiquidChip> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: LiquidGlass(
        tone: widget.selected ? LiquidTone.primary : LiquidTone.neutral,
        compact: true,
        radius: 20,
        pressed: _down,
        iosNative: true,

        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        child: Text(widget.label),
      ),
    );
  }
}

/// 台帐筛选：三枚液态玻璃胶囊
class LiquidSegmented extends StatelessWidget {
  const LiquidSegmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final List<MapEntry<String, String>> options; // value -> label
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final o in options)
          LiquidChip(
            label: o.value,
            selected: o.key == value,
            onTap: () => onChanged(o.key),
          ),
      ],
    );
  }
}

/// 页面切换：淡入 + 轻微横向位移（保活各页 State）
class FadeStack extends StatelessWidget {
  const FadeStack({super.key, required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    // iOS 26+ 原生液态玻璃启用时（场景里有平台视图）：混合合成下 AnimatedOpacity 隐藏的页面
    // 仍会透出来（叠层/残影），改用 Offstage 只画当前页；State 仍保留。
    // 系统开启「减少动效」时同样改为无动画切页。
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (iosNativeGlassActive || reduceMotion) {
      return Stack(
        children: [
          for (var i = 0; i < children.length; i++)
            Positioned.fill(
              child: Offstage(
                offstage: i != index,
                child: TickerMode(
                  enabled: i == index,
                  child: IgnorePointer(ignoring: i != index, child: children[i]),
                ),
              ),
            ),
        ],
      );
    }
    return Stack(
      children: [
        for (var i = 0; i < children.length; i++)
          Positioned.fill(
            child: IgnorePointer(
              ignoring: i != index,
              // 注意：不能在这里套 TickerMode——隐藏页的淡出动画需要 ticker 才能把 opacity 降到 0，
              // 一旦 muted 会卡在半透明/残留，出现两页叠影
              child: AnimatedOpacity(
                opacity: i == index ? 1 : 0,
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                child: AnimatedSlide(
                  // 方向感：去右边的页从右侧滑入，去左边的页从左侧滑入；离场页沿同侧淡出
                  offset: i == index ? Offset.zero : Offset(i > index ? 0.07 : -0.07, 0),
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                  child: children[i],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 列表项 / 卡片入场：延迟 stagger、上滑淡入（只在首次挂载播放）
class EnterTransition extends StatefulWidget {
  const EnterTransition({
    super.key,
    required this.child,
    this.index = 0,
    this.duration = const Duration(milliseconds: 360),
    this.offsetY = 14,
  });

  final Widget child;
  final int index;
  final Duration duration;
  final double offsetY;

  @override
  State<EnterTransition> createState() => _EnterTransitionState();
}

class _EnterTransitionState extends State<EnterTransition> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: widget.duration);
  Timer? _delayTimer;

  @override
  void initState() {
    super.initState();
    final delay = widget.index.clamp(0, 10) * 36;
    if (delay == 0) {
      _c.forward();
    } else {
      _delayTimer = Timer(Duration(milliseconds: delay), () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) return widget.child;
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (_, child) {
        final v = Curves.easeOutCubic.transform(_c.value);
        return Opacity(
          opacity: v,
          child: Transform.translate(
            offset: Offset(0, widget.offsetY * (1 - v)),
            child: child,
          ),
        );
      },
    );
  }
}

/// 数字滚动
class CountUp extends StatelessWidget {
  const CountUp({super.key, required this.value, this.style});

  final int value;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
      return Text('$value', style: style);
    }
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value.toDouble()),
      duration: const Duration(milliseconds: 550),
      curve: Curves.easeOutCubic,
      builder: (_, v, __) => Text('${v.round()}', style: style),
    );
  }
}

/// 与 FilledButton 参数签名兼容的液态玻璃按钮（直接替换调用处即可）
class GlassFilled extends StatefulWidget {
  const GlassFilled({
    super.key,
    this.onPressed,
    required this.child,
    this.tone = LiquidTone.primary,
    this.compact = true,
    this.expand = false,
    this.radius = 15,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final LiquidTone tone;
  final bool compact;
  final bool expand;
  final double radius;

  @override
  State<GlassFilled> createState() => _GlassFilledState();
}

class _GlassFilledState extends State<GlassFilled> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final g = LiquidGlass(
      tone: widget.tone,
      compact: widget.compact,
      radius: widget.radius,
      pressed: _down,
      iosNative: true,
      padding: widget.compact
          ? const EdgeInsets.symmetric(horizontal: 15, vertical: 9)
          : const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
      child: widget.child,
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onPressed == null ? null : (_) => setState(() => _down = true),
      onTapUp: widget.onPressed == null ? null : (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onPressed,
      child: widget.expand ? SizedBox(width: double.infinity, child: g) : g,
    );
  }
}

/// 与 TextButton 参数签名兼容的液态玻璃按钮（中性玻璃胶囊）
class GlassText extends StatefulWidget {
  const GlassText({
    super.key,
    this.onPressed,
    required this.child,
    this.tone = LiquidTone.neutral,
    this.compact = true,
    this.expand = false,
    this.radius = 15,
    this.style,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final LiquidTone tone;
  final bool compact;
  final bool expand;
  final double radius;
  final ButtonStyle? style;

  @override
  State<GlassText> createState() => _GlassTextState();
}

class _GlassTextState extends State<GlassText> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final g = LiquidGlass(
      tone: widget.tone,
      compact: widget.compact,
      radius: widget.radius,
      pressed: _down,
      shadow: false,
      iosNative: true,
      padding: widget.compact
          ? const EdgeInsets.symmetric(horizontal: 14, vertical: 8)
          : const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: widget.child,
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onPressed == null ? null : (_) => setState(() => _down = true),
      onTapUp: widget.onPressed == null ? null : (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onPressed,
      child: widget.expand ? SizedBox(width: double.infinity, child: g) : g,
    );
  }
}

/// 底部导航的液态玻璃 Tab（独立胶囊：选中蓝玻璃、未选白玻璃）
class LiquidTab extends StatefulWidget {
  const LiquidTab({
    super.key,
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<LiquidTab> createState() => _LiquidTabState();
}

class _LiquidTabState extends State<LiquidTab> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onTap,
        child: LiquidGlass(
          tone: widget.selected ? LiquidTone.primary : LiquidTone.neutral,
          radius: 20,
          compact: true,
          pressed: _down,
          iosNative: true,
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedScale(
                scale: (widget.selected && !reduce) ? 1.08 : 1.0,
                duration: reduce ? Duration.zero : const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                child: Icon(
                  widget.selected ? widget.activeIcon : widget.icon,
                  size: 21,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 玻璃图标按钮 / 工具条的图标主色（iOS 风格：白玻璃 + 蓝色 tint 图标）
const Color kLiquidIconColor = Color(0xFF1A6DD6);

/// 当前外观下中性玻璃上的图标色：浅色深蓝 / 深色提亮蓝（对深色玻璃 ≥5.2:1）
Color glassIconColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? const Color(0xFF7AB0FF) : kLiquidIconColor;

/// 工具条里的单个图标动作
class LiquidIconGroupItem {
  const LiquidIconGroupItem({required this.icon, required this.onTap, this.tooltip});
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
}

/// 液态玻璃工具条：把 AppBar 上的一组图标按钮收进同一块玻璃胶囊里
/// （按钮之间是细分隔线，不再两个圆球粘在一起；右侧由 AppBar.actionsPadding 留边）
class LiquidIconGroup extends StatelessWidget {
  const LiquidIconGroup({
    super.key,
    required this.items,
    this.size = 44,
    this.iconSize = 20,
  });

  final List<LiquidIconGroupItem> items;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final iconColor = glassIconColor(context);
    return LiquidGlass(
      tone: LiquidTone.neutral,
      compact: true,
      radius: size / 2,
      padding: EdgeInsets.zero,
      iosNative: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0)
              Container(
                width: 1,
                height: size * 0.42,
                color: iconColor.withValues(alpha: 0.20),
              ),
            _GroupIconButton(item: items[i], size: size, iconSize: iconSize),
          ],
        ],
      ),
    );
  }
}

class _GroupIconButton extends StatefulWidget {
  const _GroupIconButton({required this.item, required this.size, required this.iconSize});
  final LiquidIconGroupItem item;
  final double size;
  final double iconSize;

  @override
  State<_GroupIconButton> createState() => _GroupIconButtonState();
}

class _GroupIconButtonState extends State<_GroupIconButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    Widget w = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.item.onTap,
      child: AnimatedScale(
        scale: _down ? 0.92 : 1.0,
        duration: const Duration(milliseconds: 100),
        curve: Curves.easeOut,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Center(
            child: Icon(widget.item.icon, size: widget.iconSize, color: glassIconColor(context)),
          ),
        ),
      ),
    );
    if (widget.item.tooltip != null) {
      w = Tooltip(message: widget.item.tooltip!, child: w);
    }
    return w;
  }
}

/// iOS 26+ 使用苹果官方 Liquid Glass（SwiftUI `glassEffect` 原生材质）；
/// Android 与 iOS 26 以下继续使用本文件自绘玻璃（GLSL 折射 + 模糊）。
bool? _iosNativeGlassCache;

bool get _iosNativeGlass {
  if (!Platform.isIOS) return false;
  final cached = _iosNativeGlassCache;
  if (cached != null) return cached;
  // operatingSystemVersion 形如 "Version 27.3 (Build 24C64)"
  final m = RegExp(r'Version (\d+)').firstMatch(Platform.operatingSystemVersion);
  final major = int.tryParse(m?.group(1) ?? '');
  final ok = major != null && major >= 26;
  _iosNativeGlassCache = ok;
  return ok;
}

/// 当前是否启用了 iOS 26+ 官方液态玻璃（原生平台视图）。
/// 平台视图与 Flutter 混合合成时，透明度叠层不可靠，FadeStack 需要改用 Offstage 切页。
bool get iosNativeGlassActive => _iosNativeGlass;

/// iOS 26+ 官方液态玻璃材质平台视图（SwiftUI `glassEffect`）：
/// 只负责材质本身，不接收触摸；参数变化时通过每视图通道增量更新（避免重建平台视图）。
class _IosGlassMaterial extends StatefulWidget {
  const _IosGlassMaterial({required this.tint, required this.radius, this.invisible = false});

  /// ARGB 染色；null = 不加 tint 的标准玻璃（regular）
  final int? tint;
  final double radius;

  /// 只做合成层占位，不渲染任何材质
  final bool invisible;

  @override
  State<_IosGlassMaterial> createState() => _IosGlassMaterialState();
}

class _IosGlassMaterialState extends State<_IosGlassMaterial> {
  MethodChannel? _channel;

  Map<String, Object?> get _params => <String, Object?>{
        'style': widget.invisible ? 'invisible' : 'regular',
        'tint': widget.tint,
        'radius': widget.radius,
      };

  void _onPlatformViewCreated(int id) {
    _channel = MethodChannel('expiry/glass_$id');
  }

  @override
  void didUpdateWidget(covariant _IosGlassMaterial oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tint != widget.tint || oldWidget.radius != widget.radius) {
      _channel?.invokeMethod<void>('update', _params);
    }
  }

  @override
  Widget build(BuildContext context) {
    return UiKitView(
      viewType: 'expiry/glass',
      creationParams: _params,
      creationParamsCodec: const StandardMessageCodec(),
      onPlatformViewCreated: _onPlatformViewCreated,
      // 材质不拦截触摸：所有手势（点击/按压缩放）仍由 Flutter 侧处理
      hitTestBehavior: PlatformViewHitTestBehavior.transparent,
      gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
    );
  }
}

/// iOS 26+ 原生玻璃场景下，Flutter 平台视图混合合成会按平台视图切层；
/// 与平台视图同级的纯 Flutter 内容（弹窗里的标签/输入框等）可能被切到背景层下面而「隐身」。
/// 用一个透明的原生占位视图把整块内容“提层”到正确的合成层上。
class IosGlassLiftLayer extends StatelessWidget {
  const IosGlassLiftLayer({super.key, required this.child, this.background});

  final Widget child;

  /// 遮住合成层透上来的下层内容（弹窗白底等）；null = 不铺底色
  final Color? background;

  @override
  Widget build(BuildContext context) {
    if (!_iosNativeGlass) return child;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: _IosGlassMaterial(tint: null, radius: 0, invisible: true),
          ),
        ),
        if (background != null)
          Positioned.fill(child: IgnorePointer(child: ColoredBox(color: background!))),
        child,
      ],
    );
  }
}

/// 阻断「固有尺寸(intrinsic)」查询穿透到 [LiquidGlass] 内部的 LayoutBuilder：
/// AlertDialog 的 actions 会先问按钮的固有宽高，而 LayoutBuilder 不支持 intrinsic
/// （debug 下直接抛 assert，导致弹窗不渲染）。这里返回一个保守的按钮尺寸，
/// 正常布局仍按实际约束走。
class _GlassIntrinsicBox extends SingleChildRenderObjectWidget {
  const _GlassIntrinsicBox({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGlassIntrinsicBox();
}

class _RenderGlassIntrinsicBox extends RenderProxyBox {
  static const double _w = 72;
  static const double _h = 40;

  @override
  double computeMinIntrinsicWidth(double height) => _w;

  @override
  double computeMaxIntrinsicWidth(double height) => _w;

  @override
  double computeMinIntrinsicHeight(double width) => _h;

  @override
  double computeMaxIntrinsicHeight(double width) => _h;
}
