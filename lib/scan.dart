import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'main.dart';
import 'models.dart';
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
      const SnackBar(content: Text('还没有物料，请先到「物料」页新增或绑定模板号')),
    );
    return;
  }

  final config = {
    'warn1': store.warn1,
    'warn2': store.warn2,
    'operator': store.operator,
    'location': store.lastLoc,
    'materials': store.materials
        .where((m) => m.templateNo.trim().isNotEmpty)
        .map((m) => {'tpl': m.templateNo.trim(), 'name': m.name})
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

  // 本次扫到、但还没有物料的模板号（建档后相关记录会自动归到物料下）
  final unbound = <String>[];
  for (final p in codes) {
    final tpl = p.templateNo.trim();
    if (tpl.isEmpty) continue;
    if (store.materialByTpl(tpl) != null) continue;
    if (!unbound.contains(tpl)) unbound.add(tpl);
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

  // 有未建档的模板号：汇总提示一次，点「去建档」逐个补名字（预填模板号）
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('有 ${unbound.length} 个模板号未建档'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('这些标签已经入账了，但还认不出是什么物料。现在起个名字，以后扫同一模板就能自动认出：',
              style: TextStyle(fontSize: 13, height: 1.5)),
          const SizedBox(height: 10),
          ...unbound.map((t) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('模板 #$t',
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
              )),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('以后再说')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('去建档')),
      ],
    ),
  );

  if (go != true || !context.mounted) return;

  var done = 0;
  for (final tpl in unbound) {
    if (!context.mounted) return;
    final saved = await showMaterialEditor(context, presetTpl: tpl);
    if (!saved) break;
    done++;
  }
  if (context.mounted && done > 0) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已建档 $done 个，之前的记录已自动归到对应物料下')),
    );
  }
}

/// 扫码结果解析失败时的提示
Future<void> showUnknownCodeSheet(BuildContext context, String raw) async {
  await showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('这个码不是效期标签'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('没有识别出「ID*类型*时间*份数*模板号」这套结构。', style: TextStyle(fontSize: 13)),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: const Color(0xFFF4F5F7), borderRadius: BorderRadius.circular(8)),
            child: Text(raw, style: const TextStyle(fontSize: 11, fontFamily: 'monospace')),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('关闭')),
        FilledButton(
          onPressed: () {
            Navigator.pop(ctx);
            showManualSheet(context);
          },
          child: const Text('手动录入'),
        ),
      ],
    ),
  );
}

/// 扫码/录入确认页。返回 true 表示已入库
Future<bool?> showConfirmSheet(BuildContext context, ParsedCode p) async {
  if (!p.ok) {
    await showUnknownCodeSheet(context, p.raw);
    return false;
  }

  final bound = store.materialByTpl(p.templateNo);
  final dup = store.findDup(p.codeId);
  final nameCtrl = TextEditingController(text: bound?.name ?? '');
  final qtyCtrl = TextEditingController(text: '${p.qty}');
  final locCtrl = TextEditingController(text: store.lastLoc.isNotEmpty ? store.lastLoc : (bound?.location ?? ''));
  final opCtrl = TextEditingController(text: store.operator);
  final noteCtrl = TextEditingController();
  String? pickedId;
  final b = bucketOf(p.expireAt, warn1: store.warn1, warn2: store.warn2);
  final color = bucketColor(b);

  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(child: Text('确认入账', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
              ],
            ),
            if (dup != null)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(color: const Color(0xFFFEF3E2), borderRadius: BorderRadius.circular(12)),
                child: Text(
                  '这个标签已经录过了：${dup.materialName} · ${fmtShort(dup.scannedAt)} 由 ${dup.operator.isEmpty ? '未署名' : dup.operator} 录入。继续保存会新增一条重复记录。',
                  style: const TextStyle(fontSize: 12.5, color: kUrgent, height: 1.5),
                ),
              ),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.black.withValues(alpha: 0.08)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('效期（从二维码第 3 段读出）', style: TextStyle(fontSize: 11.5, color: Colors.black45)),
                  const SizedBox(height: 2),
                  Text(fmtDT(p.expireAt), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text('${fmtRest(p.expireAt - DateTime.now().millisecondsSinceEpoch)} · ${bucketLabel(b)}',
                      style: TextStyle(fontSize: 12.5, color: color)),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (bound != null) ...[
              _label('物料（模板 #${p.templateNo} 已绑定）'),
              TextField(controller: nameCtrl, readOnly: true, decoration: const InputDecoration(border: OutlineInputBorder())),
            ] else ...[
              _label('物料名称 · 模板 #${p.templateNo} 还没绑定'),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(hintText: '例如：咖啡豆（开封）', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 6),
              const Text('保存后自动把该模板号绑定到这个物料，以后扫码自动认出',
                  style: TextStyle(fontSize: 11.5, color: Colors.black45)),
              const SizedBox(height: 10),
              _label('或选择已有物料'),
              DropdownButtonFormField<String>(
                initialValue: pickedId,
                decoration: const InputDecoration(border: OutlineInputBorder()),
                items: [
                  const DropdownMenuItem(value: null, child: Text('— 不选 —')),
                  ...store.materials.map((m) => DropdownMenuItem(
                        value: m.id,
                        child: Text(m.name + (m.templateNo.isNotEmpty ? '（现绑 #${m.templateNo}）' : '')),
                      )),
                ],
                onChanged: (v) => pickedId = v,
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _field('份数', qtyCtrl, keyboard: TextInputType.number)),
                const SizedBox(width: 10),
                Expanded(child: _field('存放位置', locCtrl)),
              ],
            ),
            const SizedBox(height: 12),
            _field('操作人', opCtrl),
            const SizedBox(height: 12),
            _field('备注（可选）', noteCtrl),
            const SizedBox(height: 8),
            Text('扫码原文', style: TextStyle(fontSize: 11, color: Colors.black.withValues(alpha: 0.35))),
            const SizedBox(height: 4),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: const Color(0xFFF4F5F7), borderRadius: BorderRadius.circular(8)),
              child: Text(p.raw, style: const TextStyle(fontSize: 10.5, fontFamily: 'monospace')),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('再扫一张'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () {
                      store.addFromCode(
                        p,
                        overrideName: nameCtrl.text.trim(),
                        pickedMaterialId: pickedId,
                        qty: int.tryParse(qtyCtrl.text) ?? 1,
                        location: locCtrl.text.trim(),
                        operatorName: opCtrl.text.trim(),
                        note: noteCtrl.text.trim(),
                      );
                      Navigator.pop(ctx, true);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('已入账：${nameCtrl.text.trim()} · ${fmtRest(p.expireAt - DateTime.now().millisecondsSinceEpoch)}')),
                      );
                    },
                    child: const Text('确认入账'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  return result;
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

/// 手动录入（扫不出或没有二维码时用）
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

  await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSt) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                const Expanded(child: Text('手动录入', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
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
                    ActionChip(
                      label: Text(h % 24 == 0 && h >= 24 ? '+${h ~/ 24} 天' : '+$h 小时', style: const TextStyle(fontSize: 12)),
                      onPressed: () => setSt(() => expire = DateTime.now().add(Duration(hours: h))),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.event, size: 18),
                label: Text('精确时间：${fmtDT(expire.millisecondsSinceEpoch)}'),
                onPressed: () async {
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
              FilledButton(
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
          ),
        ),
      ),
    ),
  );
}

/// 处理一条记录
Future<void> showDoneSheet(BuildContext context, ExpiryRecord r) async {
  String act = '已用掉';
  final opCtrl = TextEditingController(text: store.operator);
  final noteCtrl = TextEditingController();
  await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSt) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                const Expanded(child: Text('处理记录', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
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
              FilledButton(
                onPressed: () {
                  store.markDone(r, act: act, by: opCtrl.text.trim(), note: noteCtrl.text.trim());
                  Navigator.pop(ctx, true);
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已处理：${r.materialName}')));
                },
                child: const Text('确认处理'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () {
                  store.restoreActive(r);
                  Navigator.pop(ctx, true);
                },
                child: const Text('恢复为在库'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<void> copyToClipboard(String text) async {
  await Clipboard.setData(ClipboardData(text: text));
}
