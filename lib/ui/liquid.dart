import 'dart:async';

import 'package:flutter/material.dart';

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
      return const Color(0xFF1F8A4C);
    case LiquidTone.danger:
      return const Color(0xFFCF3726);
    case LiquidTone.warn:
      return const Color(0xFFD97706);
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
  });

  final Widget child;
  final LiquidTone tone;
  final Color? color;
  final double radius;
  final EdgeInsets padding;
  final bool compact;
  final bool pressed;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final base = color ?? liquidToneColor(tone);
    final isNeutral = tone == LiquidTone.neutral && color == null;
    final top = isNeutral ? Colors.white.withValues(alpha: 0.88) : Color.lerp(base, Colors.white, 0.30)!;
    final bottom = isNeutral ? Colors.white.withValues(alpha: 0.60) : Color.lerp(base, Colors.black, 0.12)!;
    final fg = isNeutral ? const Color(0xFF1B2430) : Colors.white;
    final br = BorderRadius.circular(radius);

    final body = ClipRRect(
      borderRadius: br,
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [top, bottom],
                ),
              ),
            ),
          ),
          // 顶部镜面高光
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: compact ? 14 : 22,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.white.withValues(alpha: isNeutral ? 0.9 : 0.55),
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
            height: 9,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      Colors.white.withValues(alpha: isNeutral ? 0.35 : 0.26),
                      Colors.white.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // 边缘亮线
          Positioned.fill(
            child: IgnorePointer(
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: br,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: isNeutral ? 0.95 : 0.42),
                    width: 1.2,
                  ),
                ),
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
              ),
              child: IconTheme(
                data: IconThemeData(color: fg, size: compact ? 16 : 18),
                child: child,
              ),
            ),
          ),
        ],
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
                  BoxShadow(
                    color: base.withValues(alpha: isNeutral ? 0.16 : 0.36),
                    blurRadius: 16,
                    offset: const Offset(0, 8),
                    spreadRadius: -4,
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.07),
                    blurRadius: 3,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: body,
      ),
    );
  }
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
    this.size = 42,
    this.iconSize = 20,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final LiquidTone tone;
  final double size;
  final double iconSize;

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
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Center(
            child: Icon(widget.icon, size: widget.iconSize),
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
    return Stack(
      children: [
        for (var i = 0; i < children.length; i++)
          Positioned.fill(
            child: IgnorePointer(
              ignoring: i != index,
              child: AnimatedOpacity(
                opacity: i == index ? 1 : 0,
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                child: AnimatedSlide(
                  offset: i == index ? Offset.zero : const Offset(0.03, 0),
                  duration: const Duration(milliseconds: 240),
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
