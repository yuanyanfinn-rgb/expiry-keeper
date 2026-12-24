import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'main.dart';
import 'models.dart';
import 'ui/liquid.dart';
import 'pages.dart';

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
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('有 ${unbound.length} 个物料码未建档'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('这些标签已经入账了，但还认不出是什么物料。现在起个名字，以后扫同一物料码就能自动认出：',
              style: TextStyle(fontSize: 13, height: 1.5)),
          const SizedBox(height: 10),
          ...unbound.map((code) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: SelectableText('物料码 $code',
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
              )),
        ],
      ),
      actions: [
        GlassText(onPressed: () => Navigator.pop(ctx, false), child: const Text('以后再说')),
        GlassFilled(onPressed: () => Navigator.pop(ctx, true), child: const Text('去建档')),
      ],
    ),
  );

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

Widget _label(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Text(t, style: const TextStyle(fontSize: 12, color: Colors.black54)),
    );

Widget _field(String label, TextEditingController c, {TextInputType? keyboard}) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _label(label),
      TextField(controller: c, keyboardType: keyboard, decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true)),
    ],
  );
}

/// 统一的居中悬浮弹窗外壳：白底圆角 24、柔和阴影、暗色遮罩、键盘避让（Dialog 自带 viewInsets）、内容可滚
Future<bool?> _showCenterDialog(
  BuildContext context,
  Widget Function(BuildContext ctx, StateSetter setSt) body,
) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSt) => Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 18,
        shadowColor: Colors.black.withValues(alpha: 0.35),
        insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 36),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
            // iOS 26+ 原生玻璃：整块内容提层，避免纯 Flutter 内容被合成层压到背景下面
            child: IosGlassLiftLayer(background: Colors.white, child: body(ctx, setSt)),
          ),
        ),
      ),
    ),
  );
}

/// 弹窗右上角「关闭」按钮（带 X 图标）
Widget _dialogClose(BuildContext ctx) => GlassText(
      onPressed: () => Navigator.pop(ctx, false),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [Icon(Icons.close, size: 15), SizedBox(width: 3), Text('关闭')],
      ),
    );

/// 手动录入（扫不出或没有二维码时用）—— 居中悬浮弹窗
Future<void> showManualSheet(BuildContext context) async {
  if (store.materials.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('还没有物料，请先到「物料」页新增')));
    return;
  }
  String matId = store.materials.first.id;
  DateTime expire = DateTime.now().add(const Duration(hours: 24));
  final qtyCtrl = TextEditingController(text: '1');
  final locCtrl = TextEditingController(text: store.lastLoc);
  final opCtrl = TextEditingController(text: store.operator);

  await _showCenterDialog(context, (ctx, setSt) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          const Expanded(child: Text('手动录入', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
          _dialogClose(ctx),
        ]),
        _label('物料'),
        DropdownButtonFormField<String>(
          initialValue: matId,
          decoration: const InputDecoration(border: OutlineInputBorder()),
          items: store.materials
              .map((m) => DropdownMenuItem(value: m.id, child: Text(m.name)))
              .toList(),
          onChanged: (v) => setSt(() => matId = v ?? matId),
        ),
        const SizedBox(height: 12),
        _label('效期（现在 + 时长）'),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final h in [4, 8, 12, 24, 48, 72, 168])
              LiquidChip(
                label: h % 24 == 0 && h >= 24 ? '+${h ~/ 24} 天' : '+$h 小时',
                onTap: () => setSt(() => expire = DateTime.now().add(Duration(hours: h))),
              ),
          ],
        ),
        const SizedBox(height: 8),
        LiquidButton(
          icon: Icons.event,
          label: '精确时间：${fmtDT(expire.millisecondsSinceEpoch)}',
          tone: LiquidTone.neutral,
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
            setSt(() => expire = DateTime(d.year, d.month, d.day, t.hour, t.minute));
          },
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: _field('份数', qtyCtrl, keyboard: TextInputType.number)),
          const SizedBox(width: 10),
          Expanded(child: _field('存放位置', locCtrl)),
        ]),
        const SizedBox(height: 12),
        _field('操作人', opCtrl),
        const SizedBox(height: 16),
        GlassFilled(
          onPressed: () {
            store.addManual(
              materialId: matId,
              expireAt: expire.millisecondsSinceEpoch,
              qty: int.tryParse(qtyCtrl.text) ?? 1,
              location: locCtrl.text.trim(),
              operatorName: opCtrl.text.trim(),
            );
            Navigator.pop(ctx, true);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('已保存 · ${fmtRest(expire.millisecondsSinceEpoch - DateTime.now().millisecondsSinceEpoch)}')),
            );
          },
          child: const Text('保存'),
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
  await _showCenterDialog(context, (ctx, setSt) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          const Expanded(child: Text('处理记录', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
          _dialogClose(ctx),
        ]),
        Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.black.withValues(alpha: 0.08)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${r.materialName} · ${r.qty} 份', style: const TextStyle(fontSize: 13, color: Colors.black54)),
            const SizedBox(height: 3),
            Text('效期 ${fmtDT(r.expireAt)}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
            Text(fmtRest(r.expireAt - DateTime.now().millisecondsSinceEpoch),
                style: const TextStyle(fontSize: 12.5, color: Colors.black45)),
          ]),
        ),
        const SizedBox(height: 12),
        _label('处理方式'),
        DropdownButtonFormField<String>(
          initialValue: act,
          decoration: const InputDecoration(border: OutlineInputBorder()),
          items: const [
            DropdownMenuItem(value: '已用掉', child: Text('已用掉')),
            DropdownMenuItem(value: '已废弃', child: Text('已废弃')),
            DropdownMenuItem(value: '退回仓库', child: Text('退回仓库')),
            DropdownMenuItem(value: '其他', child: Text('其他')),
          ],
          onChanged: (v) => setSt(() => act = v ?? act),
        ),
        const SizedBox(height: 12),
        _field('操作人', opCtrl),
        const SizedBox(height: 12),
        _field('备注', noteCtrl),
        const SizedBox(height: 16),
        GlassFilled(
          onPressed: () {
            store.markDone(r, act: act, by: opCtrl.text.trim(), note: noteCtrl.text.trim());
            Navigator.pop(ctx, true);
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已处理：${r.materialName}')));
          },
          child: const Text('确认处理'),
        ),
        const SizedBox(height: 8),
        GlassText(
          onPressed: () {
            store.restoreActive(r);
            Navigator.pop(ctx, true);
          },
          child: const Text('恢复为在库'),
        ),
        const SizedBox(height: 6),
        GlassText(
          tone: LiquidTone.danger,
          onPressed: () async {
            final ok = await showDialog<bool>(
              context: ctx,
              builder: (c) => AlertDialog(
                title: const Text('删除这条记录？'),
                content: Text(
                  '${r.materialName} · ${r.qty} 份\n效期 ${fmtDT(r.expireAt)} · ${recordStatusLabel(r)}\n删除后不可恢复。',
                  style: const TextStyle(fontSize: 13, height: 1.5),
                ),
                actions: [
                  GlassText(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
                  GlassFilled(
                      tone: LiquidTone.danger,
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('删除')),
                ],
              ),
            );
            if (ok != true) return;
            final name = r.materialName;
            await store.deleteRecord(r.id);
            if (!ctx.mounted) return;
            Navigator.pop(ctx, true);
            if (!context.mounted) return;
            final err = store.lastSaveError;
            ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(err == null ? '已删除：$name' : '删除后写盘失败：$err')));
          },
          child: const Text('删除记录', style: TextStyle(color: kExpired)),
        ),
      ],
    );
  });
}

Future<void> copyToClipboard(String text) async {
  await Clipboard.setData(ClipboardData(text: text));
}
