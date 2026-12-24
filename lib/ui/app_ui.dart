import 'package:flutter/material.dart';

import 'liquid.dart';
import 'tokens.dart';

/// 按压反馈：按下即缩（不等待抬手），尊重「减少动效」
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.scale = 0.98,
    this.opacity = 0.92,
    this.behavior = HitTestBehavior.opaque,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double scale;
  final double opacity;
  final HitTestBehavior behavior;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final active = widget.onTap != null && _down;
    return GestureDetector(
      behavior: widget.behavior,
      onTapDown: widget.onTap == null ? null : (_) => setState(() => _down = true),
      onTapUp: widget.onTap == null ? null : (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: active ? widget.scale : 1.0,
        duration: reduce ? Duration.zero : const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: AnimatedOpacity(
          opacity: active ? widget.opacity : 1.0,
          duration: reduce ? Duration.zero : const Duration(milliseconds: 110),
          child: widget.child,
        ),
      ),
    );
  }
}

/// 圆角卡片（内容层）：白/深色底 + 发丝边
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.margin,
    this.padding = const EdgeInsets.all(14),
    this.onTap,
    this.radius = AppRadius.card,
  });

  final Widget child;
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      margin: margin,
      padding: onTap == null ? padding : EdgeInsets.zero,
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: AppColors.line(context)),
      ),
      child: onTap == null ? child : Padding(padding: padding, child: child),
    );
    if (onTap == null) return box;
    return Semantics(
      button: true,
      child: Pressable(onTap: onTap, scale: 0.985, child: box),
    );
  }
}

/// 主按钮：实底品牌蓝（深色/破坏性为红），白字，圆角 14，高 50
class AppPrimaryButton extends StatelessWidget {
  const AppPrimaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.destructive = false,
    this.expand = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool destructive;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final bg = destructive ? AppStatus.expired : AppColors.brand(context);
    final btn = Pressable(
      onTap: onPressed,
      scale: 0.985,
      child: Container(
        height: 50,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: enabled ? bg : bg.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 19, color: Colors.white),
              const SizedBox(width: 6),
            ],
            Text(label,
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white)),
          ],
        ),
      ),
    );
    final semantic = Semantics(button: true, enabled: enabled, child: btn);
    return expand ? SizedBox(width: double.infinity, child: semantic) : semantic;
  }
}

/// 文本按钮（次要操作）：最小热区 44，颜色随语义
class AppTextButton extends StatelessWidget {
  const AppTextButton({
    super.key,
    required this.label,
    this.onPressed,
    this.destructive = false,
    this.emphasized = false,
    this.muted = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool destructive;
  final bool emphasized;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final color = destructive
        ? AppColors.status(context, AppStatus.expired)
        : muted
            ? AppColors.text2(context)
            : AppColors.brand(context);
    return Semantics(
      button: true,
      enabled: onPressed != null,
      child: Pressable(
        onTap: onPressed,
        scale: 0.96,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Center(
              widthFactor: 1,
              child: Text(label,
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: emphasized ? FontWeight.w600 : FontWeight.w500,
                      color: color)),
            ),
          ),
        ),
      ),
    );
  }
}

/// 弹窗右上角「关闭」（图标 + 文字，热区 44）
class AppCloseButton extends StatelessWidget {
  const AppCloseButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '关闭',
      excludeSemantics: true,
      child: Pressable(
      onTap: onTap,
      scale: 0.94,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.close_rounded, size: 18, color: AppColors.text2(context)),
              const SizedBox(width: 2),
              Text('关闭', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.text2(context))),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

/// 输入框（标签在上、圆角填充底、发丝边、聚焦品牌边）
class AppTextField extends StatelessWidget {
  const AppTextField({
    super.key,
    this.label,
    required this.controller,
    this.hint,
    this.keyboardType,
    this.maxLines = 1,
    this.autofocus = false,
    this.textInputAction,
    this.onSubmitted,
  });

  final String? label;
  final TextEditingController controller;
  final String? hint;
  final TextInputType? keyboardType;
  final int maxLines;
  final bool autofocus;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(AppRadius.field);
    final field = TextField(
      controller: controller,
      keyboardType: keyboardType,
      maxLines: maxLines,
      autofocus: autofocus,
      textInputAction: textInputAction,
      onSubmitted: onSubmitted,
      style: TextStyle(fontSize: 15, color: AppColors.text(context), height: 1.35),
      cursorColor: AppColors.brand(context),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(fontSize: 15, color: AppColors.text3(context)),
        filled: true,
        fillColor: AppColors.field(context),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(borderRadius: r, borderSide: BorderSide(color: AppColors.line(context))),
        enabledBorder: OutlineInputBorder(borderRadius: r, borderSide: BorderSide(color: AppColors.line(context))),
        focusedBorder: OutlineInputBorder(
            borderRadius: r, borderSide: BorderSide(color: AppColors.brand(context), width: 1.6)),
      ),
    );
    if (label == null) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Text(label!, style: AppText.sub.copyWith(color: AppColors.text2(context))),
        ),
        field,
      ],
    );
  }
}

/// 下拉选择（与输入框同一套外观）
class AppDropdown<T> extends StatelessWidget {
  const AppDropdown({
    super.key,
    this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.hint,
  });

  final String? label;
  final T value;
  final List<MapEntry<T, String>> items;
  final ValueChanged<T> onChanged;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(AppRadius.field);
    final d = DropdownButtonFormField<T>(
      initialValue: items.any((e) => e.key == value) ? value : null,
      isExpanded: true,
      icon: Icon(Icons.expand_more_rounded, size: 20, color: AppColors.text3(context)),
      dropdownColor: AppColors.dialog(context),
      borderRadius: BorderRadius.circular(14),
      style: TextStyle(fontSize: 15, color: AppColors.text(context)),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(fontSize: 15, color: AppColors.text3(context)),
        filled: true,
        fillColor: AppColors.field(context),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(borderRadius: r, borderSide: BorderSide(color: AppColors.line(context))),
        enabledBorder: OutlineInputBorder(borderRadius: r, borderSide: BorderSide(color: AppColors.line(context))),
        focusedBorder: OutlineInputBorder(
            borderRadius: r, borderSide: BorderSide(color: AppColors.brand(context), width: 1.6)),
      ),
      items: [
        for (final e in items) DropdownMenuItem<T>(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis)),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
    if (label == null) return d;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Text(label!, style: AppText.sub.copyWith(color: AppColors.text2(context))),
        ),
        d,
      ],
    );
  }
}

/// 分组标题（设置 / 列表分组）
class AppSectionLabel extends StatelessWidget {
  const AppSectionLabel(this.title, {super.key, this.padding});
  final String title;
  final EdgeInsetsGeometry? padding;
  @override
  Widget build(BuildContext context) => Padding(
        padding: padding ?? const EdgeInsets.fromLTRB(4, 18, 4, 8),
        child: Text(title,
            style: AppText.subStrong.copyWith(color: AppColors.text3(context), fontWeight: FontWeight.w500)),
      );
}

/// 分组列表卡片：多行共享一个圆角卡，行间发丝线（iOS 分组列表样式）
class AppGroup extends StatelessWidget {
  const AppGroup({super.key, required this.children, this.margin});

  final List<Widget> children;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final out = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      out.add(children[i]);
      if (i < children.length - 1) {
        out.add(Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Container(height: 0.7, color: AppColors.line(context)),
        ));
      }
    }
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: out),
    );
  }
}

/// 分组列表里的一行：主标题 + 说明 + 右侧箭头
class AppGroupRow extends StatelessWidget {
  const AppGroupRow({
    super.key,
    required this.title,
    this.subtitle,
    this.trailingText,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final String? trailingText;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      child: Pressable(
      onTap: onTap,
      scale: 0.99,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppText.body.copyWith(color: AppColors.text(context))),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(subtitle!, style: AppText.sub.copyWith(color: AppColors.text2(context))),
                    ],
                  ],
                ),
              ),
              if (trailingText != null) ...[
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 130),
                  child: Text(
                    trailingText!,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.sub.copyWith(color: AppColors.text2(context)),
                  ),
                ),
              ],
              const SizedBox(width: 2),
              Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.text3(context)),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

/// 空状态：图标 + 标题 + 说明 + 可选操作
class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.caption,
    this.actions = const [],
  });

  final IconData icon;
  final String title;
  final String? caption;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 44),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: AppColors.brand(context).withValues(alpha: 0.10),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 28, color: AppColors.brand(context)),
          ),
          const SizedBox(height: 14),
          Text(title,
              textAlign: TextAlign.center,
              style: AppText.title.copyWith(fontSize: 16, color: AppColors.text(context))),
          if (caption != null) ...[
            const SizedBox(height: 6),
            Text(caption!,
                textAlign: TextAlign.center,
                style: AppText.sub.copyWith(color: AppColors.text2(context), height: 1.45)),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(spacing: 8, alignment: WrapAlignment.center, children: actions),
          ],
        ],
      ),
    );
  }
}

/// 统一的居中弹窗外壳：圆角 26、自适应深浅、键盘避让、内容可滚。
/// 入场：淡入 + 从 0.95 放大 + 轻微上移（easeOutCubic，300ms）；退场对称收回。
/// iOS 26+ 原生玻璃下整块内容提层（避免纯 Flutter 内容被平台视图合成层压住）。
Future<T?> showAppModal<T>(
  BuildContext context,
  Widget Function(BuildContext ctx, StateSetter setSt) body, {
  bool barrierDismissible = true,
}) {
  final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: '关闭',
    barrierColor: AppColors.scrim,
    transitionDuration: reduce ? Duration.zero : const Duration(milliseconds: 300),
    pageBuilder: (ctx, _, __) => StatefulBuilder(
      builder: (ctx, setSt) {
        final surface = AppColors.dialog(ctx);
        return Dialog(
          backgroundColor: surface,
          surfaceTintColor: Colors.transparent,
          elevation: 24,
          shadowColor: AppColors.shadow(ctx),
          insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 32),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.dialog)),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              child: IosGlassLiftLayer(background: surface, child: body(ctx, setSt)),
            ),
          ),
        );
      },
    ),
    transitionBuilder: (ctx, animation, secondary, child) {
      if (reduce) return child;
      final curved = CurvedAnimation(
          parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 0.035), end: Offset.zero).animate(curved),
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.95, end: 1.0).animate(curved),
            child: child,
          ),
        ),
      );
    },
  );
}

/// 弹窗标题行：标题 + 「关闭」
Widget appModalHeader(BuildContext ctx, String title) {
  return Padding(
    padding: const EdgeInsets.only(left: 2, bottom: 10),
    child: Row(
      children: [
        Expanded(
          child: Text(title,
              style: AppText.dialogTitle.copyWith(color: AppColors.text(ctx))),
        ),
        AppCloseButton(onTap: () => Navigator.pop(ctx)),
      ],
    ),
  );
}

/// Apple 风格提醒框（确认删除等破坏性操作）：标题 + 说明 + 竖排按钮
Future<bool> showAppAlert(
  BuildContext context, {
  required String title,
  String? message,
  String cancelText = '取消',
  required String confirmText,
  bool destructive = false,
}) async {
  final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
  final res = await showGeneralDialog<bool>(
    context: context,
    barrierLabel: '关闭',
    barrierColor: AppColors.scrim,
    transitionDuration: reduce ? Duration.zero : const Duration(milliseconds: 280),
    pageBuilder: (ctx, _, __) {
      final surface = AppColors.dialog(ctx);
      final confirmColor =
          destructive ? AppColors.status(ctx, AppStatus.expired) : AppColors.brand(ctx);
      Widget btn(String label, Color color, VoidCallback onTap) {
        return Pressable(
          onTap: onTap,
          scale: 0.99,
          child: SizedBox(
            height: 47,
            child: Center(
              child: Text(label,
                  style: TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w600, color: color)),
            ),
          ),
        );
      }

      return Dialog(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 24,
        shadowColor: AppColors.shadow(ctx),
        insetPadding: const EdgeInsets.symmetric(horizontal: 48, vertical: 32),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: IosGlassLiftLayer(
            background: surface,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
                  child: Column(
                    children: [
                      Text(title,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                              color: AppColors.text(ctx))),
                      if (message != null) ...[
                        const SizedBox(height: 6),
                        Text(message,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.text2(ctx))),
                      ],
                    ],
                  ),
                ),
                Container(height: 0.7, color: AppColors.line(ctx)),
                btn(confirmText, confirmColor, () => Navigator.pop(ctx, true)),
                Container(height: 0.7, color: AppColors.line(ctx)),
                btn(cancelText, AppColors.brand(ctx), () => Navigator.pop(ctx, false)),
              ],
            ),
          ),
        ),
      );
    },
    transitionBuilder: (ctx, animation, secondary, child) {
      if (reduce) return child;
      final curved = CurvedAnimation(
          parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
  return res ?? false;
}

/// 二级页面推入转场：从右侧滑入 + 淡入（0.12 → 0），退场沿原路返回，320ms easeOutCubic
Route<T> appPageRoute<T>(Widget page) {
  return PageRouteBuilder<T>(
    pageBuilder: (_, __, ___) => page,
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    transitionsBuilder: (ctx, animation, secondary, child) {
      final reduce = MediaQuery.maybeOf(ctx)?.disableAnimations ?? false;
      if (reduce) return child;
      final curved = CurvedAnimation(
          parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
      // 被新页面盖住时本页轻微缩小（层次感），盖回去时复原
      final covered = Tween<double>(begin: 1.0, end: 0.96).animate(CurvedAnimation(
          parent: secondary, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic));
      return ScaleTransition(
        scale: covered,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0.12, 0), end: Offset.zero).animate(curved),
          child: FadeTransition(opacity: curved, child: child),
        ),
      );
    },
  );
}
