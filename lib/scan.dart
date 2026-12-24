import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'main.dart';
import 'models.dart';
import 'pages.dart';
import 'ui/app_ui.dart';
import 'ui/liquid.dart';
import 'ui/tokens.dart';

/// 原生扫码（Camera + zxing，纯 Java，不依赖 Google Play 服务）
const MethodChannel _scanChannel = MethodChannel('expiry/scan');

Future<String?> nativeScan(Map<String, dynamic> config) async {
  try {
    return await _scanChannel.invokeMethod<String>('scan', {'config': jsonEncode(config)});
  } on PlatformException catch (e) {
    return '__ERR__${e.message ?? e.code}';
  } catch (e) {
    return '__ERR__$e';
  }
}

/// 连续扫码 → 批量入账 → 汇总提示（扫到的每一张都会即时在原生页显示是否过期）
Future<void> startScanFlow(BuildContext context) async {
  if (store.materials.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('还没有物料，请先到「物料」页新增并填写物料码')),
    );
    return;
  }

  final config = {
    'warn1': store.warn1,
    'warn2': store.warn2,
    'operator': store.operator,
    'location': store.lastLoc,
    'materials': store.materials
        .where((m) => m.materialCode.trim().isNotEmpty)
        .map((m) => {'code': m.materialCode.trim(), 'name': m.name})
        .toList(),
  };

  final raw = await nativeScan(config);
  if (!context.mounted) return;
  if (raw == null || raw.isEmpty) return;

  if (raw.startsWith('__ERR__')) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('扫码启动失败：${raw.substring(7)}')),
    );
    return;
  }

  List<dynamic> items;
  try {
    final data = jsonDecode(raw) as Map<String, dynamic>;
    items = (data['items'] as List?) ?? [];
  } catch (e) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('扫码结果解析失败：$e')),
    );
    return;
  }

  if (items.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('这一轮没有扫到有效标签')),
    );
    return;
  }

  final codes = <ParsedCode>[];
  var expired = 0, urgent = 0, normal = 0;
  final now = DateTime.now().millisecondsSinceEpoch;
  for (final it in items) {
    final p = parseCode((it['raw'] ?? '').toString());
    if (!p.ok) continue;
    codes.add(p);
    final rest = p.expireAt - now;
    if (rest <= 0) {
      expired++;
    } else if (rest <= store.warn1 * 3600000) {
      urgent++;
    } else {
      normal++;
    }
  }

  final added = await store.addScannedRecords(
    codes,
    location: store.lastLoc,
    operatorName: store.operator,
  );
  if (added > 0) HapticFeedback.mediumImpact();

  // 本次扫到、但还没有物料认领的物料码（第 1 段；建档后相关记录会自动归到物料下）
  final unbound = <String>[];
  for (final p in codes) {
    final code = p.codeId.trim();
    if (code.isEmpty) continue;
    if (store.materialByCode(code) != null) continue;
    if (!unbound.contains(code)) unbound.add(code);
  }

  if (!context.mounted) return;
  final parts = <String>[];
  if (expired > 0) parts.add('已过期 $expired');
  if (urgent > 0) parts.add('24h 内 $urgent');
  if (normal > 0) parts.add('正常 $normal');
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 3),
      content: Text('已入账 $added 件${parts.isEmpty ? '' : '（${parts.join(' · ')}）'}'),
    ),
  );

  if (unbound.isEmpty) return;

  // 有未建档的物料码：汇总提示一次，点「去建档」逐个补名字（预填物料码）
  final go = await showAppModal<bool>(context, (ctx, setSt) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 8),
          child: Text('有 ${unbound.length} 个物料码未建档',
              style: AppText.dialogTitle.copyWith(color: AppColors.text(ctx))),
        ),
        Text('这些标签已经入账了，但还认不出是什么物料。现在起个名字，以后扫同一物料码就能自动认出：',
            style: AppText.sub.copyWith(color: AppColors.text2(ctx), height: 1.5)),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.field(ctx),
            borderRadius: BorderRadius.circular(AppRadius.field),
            border: Border.all(color: AppColors.line(ctx)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < unbound.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: SelectableText('物料码 ${unbound[i]}',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.text(ctx))),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        AppPrimaryButton(label: '去建档', onPressed: () => Navigator.pop(ctx, true)),
        const SizedBox(height: 2),
        Center(
          child: AppTextButton(label: '以后再说', muted: true, onPressed: () => Navigator.pop(ctx, false)),
        ),
      ],
    );
  });

  if (go != true || !context.mounted) return;

  var done = 0;
  for (final code in unbound) {
    if (!context.mounted) return;
    final saved = await showMaterialEditor(context, presetCode: code);
    if (!saved) break;
    done++;
  }
  if (context.mounted && done > 0) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已建档 $done 个，之前的记录已自动归到对应物料下')),
    );
  }
}

/// 手动录入（扫不出或没有二维码时用）—— 居中悬浮弹窗
Future<void> showManualSheet(BuildContext context) async {
  if (store.materials.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('还没有物料，请先到「物料」页新增')));
    return;
  }
  String matId = store.materials.first.id;
  DateTime expire = DateTime.now().add(const Duration(hours: 24));
  int? quickHours = 24;
  final qtyCtrl = TextEditingController(text: '1');
  final locCtrl = TextEditingController(text: store.lastLoc);
  final opCtrl = TextEditingController(text: store.operator);

  await showAppModal(context, (ctx, setSt) {
    final text2 = AppColors.text2(ctx);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        appModalHeader(ctx, '手动录入'),
        AppDropdown<String>(
          label: '物料',
          value: matId,
          items: [for (final m in store.materials) MapEntry(m.id, m.name)],
          onChanged: (v) => setSt(() => matId = v),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Text('效期（现在 + 时长）', style: AppText.sub.copyWith(color: text2)),
        ),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final h in [4, 8, 12, 24, 48, 72, 168])
              LiquidChip(
                label: h % 24 == 0 && h >= 24 ? '+${h ~/ 24} 天' : '+$h 小时',
                selected: quickHours == h,
                onTap: () => setSt(() {
                  quickHours = h;
                  expire = DateTime.now().add(Duration(hours: h));
                }),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Pressable(
          onTap: () async {
            final d = await showDatePicker(
              context: ctx,
              initialDate: expire,
              firstDate: DateTime.now().subtract(const Duration(days: 30)),
              lastDate: DateTime.now().add(const Duration(days: 730)),
            );
            if (d == null || !ctx.mounted) return;
            final t = await showTimePicker(context: ctx, initialTime: TimeOfDay.fromDateTime(expire));
            if (t == null) return;
            setSt(() {
              quickHours = null;
              expire = DateTime(d.year, d.month, d.day, t.hour, t.minute);
            });
          },
          scale: 0.985,
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: AppColors.field(ctx),
              borderRadius: BorderRadius.circular(AppRadius.field),
              border: Border.all(color: AppColors.line(ctx)),
            ),
            child: Row(
              children: [
                Icon(Icons.event_rounded, size: 18, color: AppColors.brand(ctx)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('精确时间：${fmtDT(expire.millisecondsSinceEpoch)}',
                      style: TextStyle(fontSize: 15, color: AppColors.text(ctx))),
                ),
                Icon(Icons.expand_more_rounded, size: 20, color: AppColors.text3(ctx)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: AppTextField(label: '份数', controller: qtyCtrl, keyboardType: TextInputType.number)),
          const SizedBox(width: 10),
          Expanded(child: AppTextField(label: '存放位置', controller: locCtrl)),
        ]),
        const SizedBox(height: 12),
        AppTextField(label: '操作人', controller: opCtrl),
        const SizedBox(height: 18),
        AppPrimaryButton(
          label: '保存',
          onPressed: () {
            store.addManual(
              materialId: matId,
              expireAt: expire.millisecondsSinceEpoch,
              qty: int.tryParse(qtyCtrl.text) ?? 1,
              location: locCtrl.text.trim(),
              operatorName: opCtrl.text.trim(),
            );
            HapticFeedback.mediumImpact();
            Navigator.pop(ctx, true);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                  content: Text('已保存 · ${fmtRest(expire.millisecondsSinceEpoch - DateTime.now().millisecondsSinceEpoch)}')),
            );
          },
        ),
      ],
    );
  });
}

/// 处理一条记录 —— 居中悬浮弹窗
Future<void> showDoneSheet(BuildContext context, ExpiryRecord r) async {
  String act = '已用掉';
  final opCtrl = TextEditingController(text: store.operator);
  final noteCtrl = TextEditingController();
  await showAppModal(context, (ctx, setSt) {
    final base = bucketColor(bucketOf(r.expireAt));
    final statusFg = AppColors.status(ctx, base);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        appModalHeader(ctx, '处理记录'),
        AppCard(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${r.materialName} · ${r.qty} 份',
                style: AppText.sub.copyWith(color: AppColors.text2(ctx))),
            const SizedBox(height: 4),
            Text('效期 ${fmtDT(r.expireAt)}',
                style: AppText.title.copyWith(fontSize: 18, color: AppColors.text(ctx))),
            const SizedBox(height: 2),
            Text(fmtRest(r.expireAt - DateTime.now().millisecondsSinceEpoch),
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: statusFg)),
          ]),
        ),
        const SizedBox(height: 12),
        AppDropdown<String>(
          label: '处理方式',
          value: act,
          items: const [
            MapEntry('已用掉', '已用掉'),
            MapEntry('已废弃', '已废弃'),
            MapEntry('退回仓库', '退回仓库'),
            MapEntry('其他', '其他'),
          ],
          onChanged: (v) => setSt(() => act = v),
        ),
        const SizedBox(height: 12),
        AppTextField(label: '操作人', controller: opCtrl),
        const SizedBox(height: 12),
        AppTextField(label: '备注', controller: noteCtrl),
        const SizedBox(height: 18),
        AppPrimaryButton(
          label: '确认处理',
          onPressed: () {
            store.markDone(r, act: act, by: opCtrl.text.trim(), note: noteCtrl.text.trim());
            HapticFeedback.mediumImpact();
            Navigator.pop(ctx, true);
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已处理：${r.materialName}')));
          },
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AppTextButton(
              label: '恢复为在库',
              onPressed: () {
                store.restoreActive(r);
                HapticFeedback.selectionClick();
                Navigator.pop(ctx, true);
              },
            ),
            AppTextButton(
              label: '删除记录',
              destructive: true,
              onPressed: () async {
                final ok = await showAppAlert(
                  ctx,
                  title: '删除这条记录？',
                  message: '${r.materialName} · ${r.qty} 份\n效期 ${fmtDT(r.expireAt)} · ${recordStatusLabel(r)}\n删除后不可恢复。',
                  confirmText: '删除',
                  destructive: true,
                );
                if (!ok || !ctx.mounted) return;
                final name = r.materialName;
                await store.deleteRecord(r.id);
                HapticFeedback.lightImpact();
                if (!ctx.mounted) return;
                Navigator.pop(ctx, true);
                if (!context.mounted) return;
                final err = store.lastSaveError;
                ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(err == null ? '已删除：$name' : '删除后写盘失败：$err')));
              },
            ),
          ],
        ),
      ],
    );
  });
}

Future<void> copyToClipboard(String text) async {
  await Clipboard.setData(ClipboardData(text: text));
}
