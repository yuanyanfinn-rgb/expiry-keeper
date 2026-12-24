import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_ui.dart';
import 'tokens.dart';

const List<String> _weekShort = ['一', '二', '三', '四', '五', '六', '日'];
const List<String> _weekLong = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

String _dateLabel(DateTime d) =>
    '${d.year}年${d.month}月${d.day}日 ${_weekLong[d.weekday - 1]}';
String _two(int v) => v.toString().padLeft(2, '0');
DateTime _onlyDate(DateTime d) => DateTime(d.year, d.month, d.day);

/// 选择日期（中文日历，App 自绘 Apple 风格，不使用系统日期面板）
Future<DateTime?> showAppDatePicker(
  BuildContext context, {
  required DateTime initialDate,
  DateTime? firstDate,
  DateTime? lastDate,
  String title = '选择日期',
}) =>
    _showPicker(context,
        initial: initialDate,
        firstDate: firstDate,
        lastDate: lastDate,
        withTime: false,
        title: title);

/// 选择日期 + 时间（中文日历 + 24 小时制滚轮）
Future<DateTime?> showAppDateTimePicker(
  BuildContext context, {
  required DateTime initial,
  DateTime? firstDate,
  DateTime? lastDate,
  String title = '选择日期与时间',
}) =>
    _showPicker(context,
        initial: initial,
        firstDate: firstDate,
        lastDate: lastDate,
        withTime: true,
        title: title);

/// 仅选择时间（24 小时制滚轮）
Future<TimeOfDay?> showAppTimePicker(
  BuildContext context, {
  required TimeOfDay initial,
  String title = '选择时间',
}) async {
  var hour = initial.hour;
  var minute = initial.minute;
  return showAppModal<TimeOfDay>(context, (ctx, setSt) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        appModalHeader(ctx, title),
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 4),
          child: Text('24 小时制 · ${_two(hour)}:${_two(minute)}',
              style: AppText.sub.copyWith(color: AppColors.text2(ctx))),
        ),
        _TimeWheels(
          hour: hour,
          minute: minute,
          onHour: (v) => setSt(() => hour = v),
          onMinute: (v) => setSt(() => minute = v),
        ),
        const SizedBox(height: 18),
        AppPrimaryButton(
          label: '确定',
          onPressed: () =>
              Navigator.pop(ctx, TimeOfDay(hour: hour, minute: minute)),
        ),
      ],
    );
  });
}

Future<DateTime?> _showPicker(
  BuildContext context, {
  required DateTime initial,
  DateTime? firstDate,
  DateTime? lastDate,
  required bool withTime,
  required String title,
}) {
  final first = firstDate == null ? null : _onlyDate(firstDate);
  final last = lastDate == null ? null : _onlyDate(lastDate);
  var selected = _onlyDate(initial);
  if (first != null && selected.isBefore(first)) selected = first;
  if (last != null && selected.isAfter(last)) selected = last;
  var month = DateTime(selected.year, selected.month, 1);
  var hour = initial.hour;
  var minute = initial.minute;

  return showAppModal<DateTime>(context, (ctx, setSt) {
    final text2 = AppColors.text2(ctx);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        appModalHeader(ctx, title),
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 8),
          child: Text(
            withTime
                ? '${_dateLabel(selected)} · ${_two(hour)}:${_two(minute)}'
                : _dateLabel(selected),
            style:
                AppText.sub.copyWith(color: text2, fontWeight: FontWeight.w500),
          ),
        ),
        _Calendar(
          month: month,
          selected: selected,
          firstDate: first,
          lastDate: last,
          onMonth: (m) => setSt(() => month = m),
          onPick: (d) => setSt(() => selected = d),
        ),
        if (withTime) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 2),
            child:
                Text('时间（24 小时制）', style: AppText.sub.copyWith(color: text2)),
          ),
          _TimeWheels(
            hour: hour,
            minute: minute,
            onHour: (v) => setSt(() => hour = v),
            onMinute: (v) => setSt(() => minute = v),
          ),
        ],
        const SizedBox(height: 18),
        AppPrimaryButton(
          label: '确定',
          onPressed: () {
            final out = withTime
                ? DateTime(
                    selected.year, selected.month, selected.day, hour, minute)
                : selected;
            Navigator.pop(ctx, out);
          },
        ),
      ],
    );
  });
}

class _Calendar extends StatelessWidget {
  const _Calendar({
    required this.month,
    required this.selected,
    required this.firstDate,
    required this.lastDate,
    required this.onMonth,
    required this.onPick,
  });

  final DateTime month;
  final DateTime selected;
  final DateTime? firstDate;
  final DateTime? lastDate;
  final ValueChanged<DateTime> onMonth;
  final ValueChanged<DateTime> onPick;

  bool _disabled(DateTime d) =>
      (firstDate != null && d.isBefore(firstDate!)) ||
      (lastDate != null && d.isAfter(lastDate!));

  @override
  Widget build(BuildContext context) {
    final brand = AppColors.brand(context);
    final today = _onlyDate(DateTime.now());
    final firstOfMonth = DateTime(month.year, month.month, 1);
    final gridStart =
        firstOfMonth.subtract(Duration(days: firstOfMonth.weekday - 1));
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final cellCount = ((firstOfMonth.weekday - 1 + daysInMonth + 6) ~/ 7) * 7;

    final canPrev = firstDate == null ||
        DateTime(month.year, month.month, 0)
            .isAfter(DateTime(firstDate!.year, firstDate!.month, 1));
    final canNext = lastDate == null ||
        DateTime(month.year, month.month + 1, 1).isBefore(lastDate!) ||
        DateUtils.isSameDay(
            DateTime(month.year, month.month + 1, 1), lastDate!);

    final rows = <Widget>[];
    for (var r = 0; r < cellCount ~/ 7; r++) {
      rows.add(Row(
        children: [
          for (var c = 0; c < 7; c++)
            Expanded(
                child: _day(context, gridStart.add(Duration(days: r * 7 + c)),
                    brand, today)),
        ],
      ));
    }

    return Column(
      children: [
        Row(
          children: [
            _NavBtn(
              icon: Icons.chevron_left_rounded,
              tooltip: '上个月',
              enabled: canPrev,
              onTap: () => onMonth(DateTime(month.year, month.month - 1, 1)),
            ),
            Expanded(
              child: Center(
                child: Text('${month.year}年${month.month}月',
                    style: AppText.title.copyWith(
                        fontSize: 16, color: AppColors.text(context))),
              ),
            ),
            _NavBtn(
              icon: Icons.chevron_right_rounded,
              tooltip: '下个月',
              enabled: canNext,
              onTap: () => onMonth(DateTime(month.year, month.month + 1, 1)),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final w in _weekShort)
              Expanded(
                child: Center(
                  child: Text(w,
                      style: AppText.caption.copyWith(
                          color: AppColors.text3(context),
                          fontWeight: FontWeight.w500)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        ...rows,
      ],
    );
  }

  Widget _day(BuildContext context, DateTime d, Color brand, DateTime today) {
    final inMonth = d.month == month.month;
    final disabled = _disabled(d);
    final sel = DateUtils.isSameDay(d, selected);
    final isToday = DateUtils.isSameDay(d, today);
    final textColor = disabled
        ? AppColors.text3(context).withValues(alpha: 0.4)
        : sel
            ? Colors.white
            : isToday
                ? brand
                : (inMonth
                    ? AppColors.text(context)
                    : AppColors.text3(context));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Semantics(
        button: true,
        selected: sel,
        label: '${d.year}年${d.month}月${d.day}日 ${_weekLong[d.weekday - 1]}',
        excludeSemantics: true,
        child: Pressable(
          onTap: disabled
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onPick(d);
                },
          scale: 0.9,
          child: SizedBox(
            height: 40,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: sel
                      ? brand
                      : (isToday
                          ? brand.withValues(alpha: 0.10)
                          : Colors.transparent),
                ),
                child: Text('${d.day}',
                    style: TextStyle(
                        fontSize: 15,
                        height: 1.1,
                        fontWeight:
                            sel || isToday ? FontWeight.w600 : FontWeight.w500,
                        color: textColor)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavBtn extends StatelessWidget {
  const _NavBtn(
      {required this.icon,
      required this.tooltip,
      required this.enabled,
      required this.onTap});

  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: enabled,
      label: tooltip,
      excludeSemantics: true,
      child: Pressable(
        onTap: enabled ? onTap : null,
        scale: 0.9,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Icon(
              icon,
              size: 24,
              color: enabled
                  ? AppColors.brand(context)
                  : AppColors.text3(context).withValues(alpha: 0.35),
            ),
          ),
        ),
      ),
    );
  }
}

class _TimeWheels extends StatefulWidget {
  const _TimeWheels({
    required this.hour,
    required this.minute,
    required this.onHour,
    required this.onMinute,
  });

  final int hour;
  final int minute;
  final ValueChanged<int> onHour;
  final ValueChanged<int> onMinute;

  @override
  State<_TimeWheels> createState() => _TimeWheelsState();
}

class _TimeWheelsState extends State<_TimeWheels> {
  late final FixedExtentScrollController _hourCtrl =
      FixedExtentScrollController(initialItem: widget.hour);
  late final FixedExtentScrollController _minCtrl =
      FixedExtentScrollController(initialItem: widget.minute);

  @override
  void dispose() {
    _hourCtrl.dispose();
    _minCtrl.dispose();
    super.dispose();
  }

  Widget _wheel(
    BuildContext context, {
    required FixedExtentScrollController controller,
    required int count,
    required int value,
    required String unit,
    required ValueChanged<int> onChanged,
  }) {
    final brand = AppColors.brand(context);
    return CupertinoPicker(
      scrollController: controller,
      itemExtent: 40,
      diameterRatio: 1.6,
      squeeze: 1.05,
      looping: true,
      backgroundColor: Colors.transparent,
      selectionOverlay: Container(
        margin: const EdgeInsets.symmetric(horizontal: 14),
        height: 40,
        decoration: BoxDecoration(
          color: brand.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      onSelectedItemChanged: onChanged,
      children: [
        for (var i = 0; i < count; i++)
          Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(_two(i),
                    style: TextStyle(
                        fontSize: 20,
                        height: 1.1,
                        fontWeight:
                            i == value ? FontWeight.w700 : FontWeight.w500,
                        color: AppColors.text(context))),
                const SizedBox(width: 3),
                Text(unit,
                    style:
                        AppText.sub.copyWith(color: AppColors.text2(context))),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // 上下渐隐遮罩：滚轮边缘的行柔和淡出，不再被硬裁成半行
    return SizedBox(
      height: 136,
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (rect) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.white,
            Colors.white,
            Colors.transparent
          ],
          stops: [0.0, 0.24, 0.76, 1.0],
        ).createShader(rect),
        child: Row(
          children: [
            Expanded(
              child: _wheel(context,
                  controller: _hourCtrl,
                  count: 24,
                  value: widget.hour,
                  unit: '时', onChanged: (v) {
                HapticFeedback.selectionClick();
                widget.onHour(v);
              }),
            ),
            Expanded(
              child: _wheel(context,
                  controller: _minCtrl,
                  count: 60,
                  value: widget.minute,
                  unit: '分', onChanged: (v) {
                HapticFeedback.selectionClick();
                widget.onMinute(v);
              }),
            ),
          ],
        ),
      ),
    );
  }
}
