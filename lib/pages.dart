import 'package:flutter/material.dart';

import 'main.dart';
import 'models.dart';
import 'scan.dart';
import 'ui/liquid.dart';

/// 在库记录卡（首页与「分档明细」共用）：左侧状态色条 + 物料名 + 倒计时 + 处理按钮
Widget recordCard(BuildContext context, ExpiryRecord r, Bucket b) {
  final color = bucketColor(b);
  final rest = r.expireAt - DateTime.now().millisecondsSinceEpoch;
  return Card(
    elevation: 0,
    margin: const EdgeInsets.only(bottom: 8),
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: Colors.black.withValues(alpha: 0.06)),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
      child: Row(
        children: [
          Container(width: 3, height: 44, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(r.materialName,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(width: 6),
                    Text('${r.qty} 份', style: const TextStyle(fontSize: 11.5, color: Colors.black45)),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(fmtRest(rest), style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w500)),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text('效期 ${fmtDT(r.expireAt)}${r.location.isNotEmpty ? ' · ${r.location}' : ''}${r.operator.isNotEmpty ? ' · ${r.operator}' : ''}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: Colors.black54)),
              ],
            ),
          ),
          LiquidButton(
            label: '处理',
            compact: true,
            expand: false,
            color: color,
            radius: 12,
            onTap: () => showDoneSheet(context, r),
          ),
        ],
      ),
    ),
  );
}

/// 首页统计卡点进来的分档明细：该档下的在库物料，按 后厨物料 / 前台物料 / 未分类 分组
class BucketDetailPage extends StatelessWidget {
  final Bucket bucket;
  const BucketDetailPage({super.key, required this.bucket});

  /// 记录 → 物料分类（未建档或未分类都归「未分类」）
  static String _catOf(ExpiryRecord r) {
    final m = store.materialByCode(r.codeId) ?? store.materialById(r.materialId);
    return normalizeMaterialCategory(m?.category);
  }

  @override
  Widget build(BuildContext context) {
    // store 变更（处理/恢复）后自动刷新
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final list = store.groupActive()[bucket]!;
        final color = bucketColor(bucket);
        final groups = <String, List<ExpiryRecord>>{
          kMaterialCatKitchen: [],
          kMaterialCatFront: [],
          kMaterialCatNone: [],
        };
        for (final r in list) {
          groups[_catOf(r)]!.add(r);
        }

        final children = <Widget>[];
        var idx = 0;
        for (final cat in const [kMaterialCatKitchen, kMaterialCatFront, kMaterialCatNone]) {
          final group = groups[cat]!;
          if (group.isEmpty) continue;
          children.add(Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 6, left: 2),
            child: Row(
              children: [
                Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                const SizedBox(width: 8),
                Text(materialCategoryLabel(cat), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(width: 8),
                Text('${group.length} 件', style: const TextStyle(fontSize: 12, color: Colors.black45)),
              ],
            ),
          ));
          for (final r in group) {
            children.add(EnterTransition(
              key: ValueKey('bd-${r.id}'),
              index: idx++,
              child: recordCard(context, r, bucket),
            ));
          }
        }

        return Scaffold(
          appBar: AppBar(
            title: Text('${bucketLabel(bucket)} · ${list.length} 件',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
            children: [
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 48),
                  child: Center(
                    child: Text('「${bucketLabel(bucket)}」下暂无在库物料',
                        style: const TextStyle(fontSize: 14, color: Colors.black45)),
                  ),
                )
              else
                ...children,
            ],
          ),
        );
      },
    );
  }
}

class MaterialsPage extends StatefulWidget {
  const MaterialsPage({super.key});

  @override
  State<MaterialsPage> createState() => _MaterialsPageState();
}

class _MaterialsPageState extends State<MaterialsPage> {
  /// 分类筛选：all / kitchen（后厨物料）/ front（前台物料）/ none（未分类）
  String filter = 'all';

  static const _filterOptions = [
    MapEntry('all', '全部'),
    MapEntry('kitchen', kMaterialCatKitchen),
    MapEntry('front', kMaterialCatFront),
    MapEntry('none', '未分类'),
  ];

  static String _catOf(MaterialItem m) => normalizeMaterialCategory(m.category);

  String get _filterLabel {
    switch (filter) {
      case 'kitchen':
        return kMaterialCatKitchen;
      case 'front':
        return kMaterialCatFront;
      case 'none':
        return '未分类';
    }
    return '全部';
  }

  @override
  Widget build(BuildContext context) {
    final all = store.materials.toList()..sort((a, b) => a.name.compareTo(b.name));
    List<MaterialItem> shown;
    switch (filter) {
      case 'kitchen':
        shown = all.where((m) => _catOf(m) == kMaterialCatKitchen).toList();
        break;
      case 'front':
        shown = all.where((m) => _catOf(m) == kMaterialCatFront).toList();
        break;
      case 'none':
        shown = all.where((m) => _catOf(m) == kMaterialCatNone).toList();
        break;
      default:
        shown = all;
    }

    final listChildren = <Widget>[];
    var idx = 0;
    if (filter == 'all') {
      // 全部分组展示：后厨物料 → 前台物料 → 未分类（空分组不显示）
      for (final cat in const [kMaterialCatKitchen, kMaterialCatFront, kMaterialCatNone]) {
        final group = all.where((m) => _catOf(m) == cat).toList();
        if (group.isEmpty) continue;
        listChildren.add(_groupHeader(materialCategoryLabel(cat), group.length));
        for (final m in group) {
          listChildren.add(_materialCard(context, m, idx++));
        }
      }
    } else {
      for (final m in shown) {
        listChildren.add(_materialCard(context, m, idx++));
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('物料', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        actions: [
          LiquidIconGroup(items: [
            LiquidIconGroupItem(icon: Icons.playlist_add, tooltip: '批量导入', onTap: () => _import(context)),
            LiquidIconGroupItem(icon: Icons.add, tooltip: '新增', onTap: () => _edit(context, null)),
          ]),
        ],
        actionsPadding: const EdgeInsets.only(right: 12),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
            child: Align(
              alignment: Alignment.centerLeft,
              child: LiquidSegmented(
                options: _filterOptions,
                value: filter,
                onChanged: (v) => setState(() => filter = v),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 120),
              children: [
                if (all.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(child: Text('还没有物料，点右上角 + 新增')),
                  )
                else if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: Center(
                      child: Text('「$_filterLabel」下还没有物料',
                          style: const TextStyle(color: Colors.black45)),
                    ),
                  )
                else
                  ...listChildren,
                const SizedBox(height: 8),
                LiquidButton(
                  label: '批量导入物料清单',
                  icon: Icons.playlist_add,
                  tone: LiquidTone.neutral,
                  expand: false,
                  onTap: () => _import(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _groupHeader(String title, int n) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 6, left: 2),
        child: Row(
          children: [
            Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(width: 8),
            Text('$n 个', style: const TextStyle(fontSize: 12, color: Colors.black45)),
          ],
        ),
      );

  Widget _materialCard(BuildContext context, MaterialItem m, int index) {
    return EnterTransition(
      key: ValueKey('mat-${m.id}'),
      index: index,
      child: Card(
        elevation: 0,
        color: Colors.white,
        margin: const EdgeInsets.only(bottom: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
          side: BorderSide(color: Colors.black.withValues(alpha: 0.06)),
        ),
        child: ListTile(
          title: Text(m.name, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500)),
          subtitle: Text(
            [
              m.materialCode.isEmpty ? '未填物料码' : '物料码 ${m.materialCode}',
              if (m.location.isNotEmpty) m.location,
              '在库 ${store.records.where((r) => r.materialId == m.id && r.status == 'active').length}',
            ].join(' · '),
            style: const TextStyle(fontSize: 11.5),
          ),
          trailing: const Icon(Icons.chevron_right, size: 18),
          onTap: () => _edit(context, m),
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, MaterialItem? m) async {
    await showMaterialEditor(context, material: m);
  }

  Future<void> _import(BuildContext context) async {
    final ctrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('批量导入物料'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('每行一个物料，格式「名称」或「名称,物料码」\n例如：新奶C,1704069127987780281', style: TextStyle(fontSize: 12)),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              maxLines: 8,
              decoration: const InputDecoration(hintText: '新奶C,1704069127987780281\n咖啡豆,1704069127987780401', border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          GlassText(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          GlassFilled(
            onPressed: () async {
              var added = 0;
              for (final line in ctrl.text.split(RegExp(r'\r?\n'))) {
                final t = line.trim();
                if (t.isEmpty) continue;
                final parts = t.split(RegExp(r'[,，\t]'));
                final name = parts[0].trim();
                if (name.isEmpty) continue;
                final code = parts.length > 1 ? parts[1].trim() : '';
                final exist = store.materials.where((m) => m.name == name).toList();
                if (exist.isNotEmpty) {
                  if (code.isNotEmpty && exist.first.materialCode.isEmpty) {
                    exist.first.materialCode = code;
                  }
                  continue;
                }
                store.materials.add(MaterialItem(
                    id: '${DateTime.now().microsecondsSinceEpoch}_$added',
                    name: name,
                    materialCode: code));
                added++;
              }
              await store.save();
              store.refresh();
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('新增 $added 个物料')));
            },
            child: const Text('导入'),
          ),
        ],
      ),
    );
  }
}

class LogPage extends StatefulWidget {
  const LogPage({super.key});
  @override
  State<LogPage> createState() => _LogPageState();
}

class _LogPageState extends State<LogPage> {
  String filter = 'active';

  @override
  Widget build(BuildContext context) {
    var list = store.records.toList()..sort((a, b) => b.scannedAt.compareTo(a.scannedAt));
    if (filter == 'active') list = list.where((r) => r.status == 'active').toList();
    if (filter == 'done') list = list.where((r) => r.status == 'done').toList();
    if (filter == 'all') list = list.where((r) => r.status != 'cleared').toList(); // 打烊清理的记录只在「历史物料」里看
    final now = DateTime.now().millisecondsSinceEpoch;

    return Scaffold(
      appBar: AppBar(
        title: const Text('台帐', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        actions: [
          LiquidIconGroup(items: [
            LiquidIconGroupItem(
              icon: Icons.history,
              tooltip: '历史物料',
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HistoryPage())),
            ),
            LiquidIconGroupItem(
              icon: Icons.ios_share,
              tooltip: '导出 CSV',
              onTap: () async {
                await copyToClipboard(recordsToCsv(list));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('已复制 ${list.length} 条记录到剪贴板，可粘贴到微信或邮件')),
                );
              },
            ),
          ]),
        ],
        actionsPadding: const EdgeInsets.only(right: 12),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
            child: LiquidSegmented(
              options: const [
                MapEntry('active', '在库'),
                MapEntry('done', '已处理'),
                MapEntry('all', '全部'),
              ],
              value: filter,
              onChanged: (v) => setState(() => filter = v),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 120),
              children: [
                if (list.isEmpty)
                  const Padding(padding: EdgeInsets.symmetric(vertical: 48), child: Center(child: Text('没有记录'))),
                for (final r in list)
                  EnterTransition(
                    key: ValueKey('log-${r.id}'),
                    index: list.indexOf(r),
                    child: Card(
                    elevation: 0,
                    color: Colors.white,
                    margin: const EdgeInsets.only(bottom: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                      side: BorderSide(color: Colors.black.withValues(alpha: 0.06)),
                    ),
                    child: ListTile(
                      title: Text('${r.materialName}  ${r.qty}份', style: const TextStyle(fontSize: 14)),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r.status == 'done'
                                ? '效期 ${fmtShort(r.expireAt)} · 已处理'
                                : r.status == 'invalid'
                                    ? '效期缺失 · 数据异常'
                                    : '效期 ${fmtShort(r.expireAt)} · ${fmtRest(r.expireAt - now)}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: r.status == 'invalid'
                                  ? kUrgent
                                  : (r.status != 'done' && r.expireAt <= now ? kExpired : Colors.black54),
                            ),
                          ),
                          Text('${r.operator.isEmpty ? '' : '${r.operator} · '}${fmtShort(r.scannedAt)} 录入',
                              style: const TextStyle(fontSize: 11, color: Colors.black38)),
                        ],
                      ),
                      onTap: () => showDoneSheet(context, r),
                    ),
                  ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 120),
        children: [
          _section('门店'),
          _item('店名', store.shop.isEmpty ? '未设置' : store.shop, () => _editText(context, '店名', store.shop, (v) {
                store.shop = v;
              })),
          _item('默认操作人', store.operator.isEmpty ? '未设置' : store.operator, () => _editText(context, '默认操作人', store.operator, (v) {
                store.operator = v;
              })),
          _item('每日营业开始时间', '${_hm(store.openH, store.openM)} · 营业前到期的物料在打烊时一并清理', () => _pickOpenTime(context)),
          _item('每日打烊时间', '${_hm(store.closeH, store.closeM)} · 打烊时自动清理到次日 ${_hm(store.openH, store.openM)} 营业前到期的在库物料', () => _pickCloseTime(context)),
          _section('提醒档位'),
          _item('临期阈值 1', '${store.warn1} 小时（进入「24 小时内」）', () => _editNum(context, '阈值 1（小时）', store.warn1, (v) {
                store.warn1 = v;
              })),
          _item('临期阈值 2', '${store.warn2} 小时（进入「3 天内」）', () => _editNum(context, '阈值 2（小时）', store.warn2, (v) {
                store.warn2 = v;
              })),
          _section('数据'),
          _item('隔天到期物料导出', '只导出 3 天内到期的在库物料（不含 24 小时内），复制到剪贴板', () async {
            final soon = filterExpiringWithin(store.records, fromHours: store.warn1, hours: store.warn2);
            await copyToClipboard(recordsToCsv(soon));
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已复制 ${soon.length} 条 3 天内到期物料')));
          }),
          _item('清理异常记录', '效期缺失或损坏、无法判断的条目（${store.invalidCount} 条）', () {
            if (store.invalidCount == 0) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('没有异常记录')));
              return;
            }
            store.removeInvalid();
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已清理')));
          }),
          _section('关于'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('古茗效期 v$kAppVersion', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                const SizedBox(height: 6),
                const Text('作者：元言', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                const SizedBox(height: 2),
                const Text('抖音号：hanhaolin215', style: TextStyle(fontSize: 12.5, color: Colors.black54)),
                const SizedBox(height: 6),
                Text('数据存在本机，不上传服务器。共 ${store.records.length} 条记录、${store.materials.length} 个物料。',
                    style: const TextStyle(fontSize: 11.5, color: Colors.black45)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
        child: Text(t, style: const TextStyle(fontSize: 12.5, color: Colors.black45, fontWeight: FontWeight.w500)),
      );

  Widget _item(String title, String sub, VoidCallback onTap) {
    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
        side: BorderSide(color: Colors.black.withValues(alpha: 0.06)),
      ),
      child: ListTile(
        title: Text(title, style: const TextStyle(fontSize: 14)),
        subtitle: Text(sub, style: const TextStyle(fontSize: 11.5)),
        trailing: const Icon(Icons.chevron_right, size: 18),
        onTap: onTap,
      ),
    );
  }

  static String _hm(int h, int m) => '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';

  /// 选择每日打烊时间：到点自动删除「今日过期物料」（效期日期 ≤ 当天，含打烊之后才到期的）
  Future<void> _pickCloseTime(BuildContext context) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: store.closeH, minute: store.closeM),
      helpText: '每日打烊时间',
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (t == null) return;
    store.closeH = t.hour;
    store.closeM = t.minute;
    await store.save();
    store.refresh();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('打烊时间已设为 ${_hm(store.closeH, store.closeM)}：每天到点自动删除当天过期物料')),
    );
  }

  /// 选择每日营业开始时间：打烊清理的边界（次日营业前到期的物料一并清理）
  Future<void> _pickOpenTime(BuildContext context) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: store.openH, minute: store.openM),
      helpText: '每日营业开始时间',
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (t == null) return;
    store.openH = t.hour;
    store.openM = t.minute;
    await store.save();
    store.refresh();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('营业开始时间已设为 ${_hm(store.openH, store.openM)}：打烊时清理到次日 ${_hm(store.openH, store.openM)} 前到期的物料')),
    );
  }

  Future<void> _editText(BuildContext context, String title, String init, void Function(String) onSave) async {
    final c = TextEditingController(text: init);
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, decoration: const InputDecoration(border: OutlineInputBorder())),
        actions: [
          GlassText(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          GlassFilled(
            onPressed: () {
              onSave(c.text.trim());
              store.save();
              store.refresh();
              Navigator.pop(ctx);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }

  Future<void> _editNum(BuildContext context, String title, int init, void Function(int) onSave) async {
    final c = TextEditingController(text: '$init');
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, keyboardType: TextInputType.number, decoration: const InputDecoration(border: OutlineInputBorder())),
        actions: [
          GlassText(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          GlassFilled(
            onPressed: () {
              final v = int.tryParse(c.text) ?? init;
              if (v > 0) onSave(v);
              store.save();
              store.refresh();
              Navigator.pop(ctx);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }
}

/// 新增/编辑物料对话框（物料页与扫码建档共用）。
/// presetCode：扫码时发现的未建档**物料码**（第 1 段），预填进去。
/// 返回 true 表示已保存落盘。
Future<bool> showMaterialEditor(
  BuildContext context, {
  MaterialItem? material,
  String? presetCode,
}) async {
  final target = material ?? store.newMaterial();
  final nameCtrl = TextEditingController(text: material?.name ?? '');
  final codeCtrl = TextEditingController(
      text: material?.materialCode ?? (presetCode ?? ''));
  var category = normalizeMaterialCategory(material?.category);
  final locCtrl = TextEditingController(text: material?.location ?? '');
  var saved = false;

  await showDialog(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Text(presetCode != null
          ? '新建物料 · 物料码 $presetCode'
          : (material == null ? '新增物料' : '编辑物料')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (presetCode != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text('这个物料码的标签已入账，起个名字就能对上号',
                    style: TextStyle(fontSize: 12, color: Colors.black.withValues(alpha: 0.5))),
              ),
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                  labelText: '名称（必填）', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: codeCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: '物料码（二维码第 1 段）',
                  hintText: '例如 1704069127987780281',
                  border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: category,
              decoration: const InputDecoration(
                  labelText: '分类', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: kMaterialCatNone, child: Text('未分类')),
                DropdownMenuItem(value: kMaterialCatKitchen, child: Text(kMaterialCatKitchen)),
                DropdownMenuItem(value: kMaterialCatFront, child: Text(kMaterialCatFront)),
              ],
              onChanged: (v) => category = normalizeMaterialCategory(v),
            ),
            const SizedBox(height: 12),
            TextField(
                controller: locCtrl,
                decoration: const InputDecoration(
                    labelText: '默认存放位置（可选）', border: OutlineInputBorder())),
          ],
        ),
      ),
      actions: [
        if (material != null)
          GlassFilled(
            tone: LiquidTone.danger,
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: ctx,
                builder: (c2) => AlertDialog(
                  title: Text('删除「${material.name}」？'),
                  content: const Text('历史记录会保留，但不再归到这个物料下。',
                      style: TextStyle(fontSize: 13)),
                  actions: [
                    GlassText(
                        onPressed: () => Navigator.pop(c2, false),
                        child: const Text('取消')),
                    GlassFilled(
                        tone: LiquidTone.danger,
                        onPressed: () => Navigator.pop(c2, true),
                        child: const Text('删除')),
                  ],
                ),
              );
              if (ok != true) return;
              final nm = material.name;
              await store.deleteMaterial(material.id);
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              if (!context.mounted) return;
              final err = store.lastSaveError;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(err == null ? '已删除：$nm' : '删除后写盘失败：$err')));
            },
            child: const Text('删除'),
          ),
        GlassText(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
        GlassFilled(
          onPressed: () async {
            final name = nameCtrl.text.trim();
            if (name.isEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('名称不能为空')));
              return;
            }
            target.name = name;
            target.materialCode = codeCtrl.text.trim();
            target.category = normalizeMaterialCategory(category);
            target.location = locCtrl.text.trim();
            await store.upsertMaterial(target);
            if (!ctx.mounted) return;
            saved = true;
            Navigator.pop(ctx);
            if (!context.mounted) return;
            final err = store.lastSaveError;
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(err == null
                    ? (material == null ? '已新增：$name' : '已保存：$name')
                    : '保存到本机失败：$err')));
          },
          child: const Text('保存'),
        ),
      ],
    ),
  );
  return saved;
}

/// 历史物料：选一个日期，显示该日期的所有物料记录。
/// 含已处理、已打烊清理的记录（打烊清理是归档标记，数据不丢）。
/// 可切换「按录入日期 / 按效期日期」。
class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});
  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  DateTime day = DateTime.now();
  String mode = 'scan'; // scan=按录入日期 / expire=按效期日期

  static const _week = ['一', '二', '三', '四', '五', '六', '日'];

  String _fmtDay(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}  周${_week[d.weekday - 1]}';

  void _shift(int days) {
    setState(() => day = DateTime(day.year, day.month, day.day + days));
  }

  Future<void> _pick() async {
    final d = await showDatePicker(
      context: context,
      initialDate: day,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      helpText: '选择日期',
    );
    if (d != null) setState(() => day = DateTime(d.year, d.month, d.day));
  }

  Color _statusColor(ExpiryRecord r) {
    switch (r.status) {
      case 'cleared':
        return Colors.black45;
      case 'done':
        return kOk;
      case 'invalid':
        return Colors.black38;
    }
    return bucketColor(bucketOf(r.expireAt));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('历史物料', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
      body: AnimatedBuilder(
        animation: store,
        builder: (context, _) {
          final list = store.historyOf(day, byExpire: mode == 'expire');
          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 2),
              child: Row(children: [
                LiquidIconButton(icon: Icons.chevron_left, tooltip: '前一天', onTap: () => _shift(-1)),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _pick,
                    child: Column(children: [
                      Text(_fmtDay(day), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text('点击选择日期 · 共 ${list.length} 条', style: const TextStyle(fontSize: 11.5, color: Colors.black45)),
                    ]),
                  ),
                ),
                LiquidIconButton(icon: Icons.chevron_right, tooltip: '后一天', onTap: () => _shift(1)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: LiquidSegmented(
                  options: const [MapEntry('scan', '按录入日期'), MapEntry('expire', '按效期日期')],
                  value: mode,
                  onChanged: (v) => setState(() => mode = v),
                ),
              ),
            ),
            Expanded(
              child: list.isEmpty
                  ? Center(child: Text('${_fmtDay(day)} 没有物料记录', style: const TextStyle(color: Colors.black45)))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 40),
                      itemCount: list.length,
                      itemBuilder: (_, i) => _card(list[i]),
                    ),
            ),
          ]);
        },
      ),
    );
  }

  Widget _card(ExpiryRecord r) {
    final color = _statusColor(r);
    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
        side: BorderSide(color: Colors.black.withValues(alpha: 0.06)),
      ),
      child: ListTile(
        title: Text('${r.materialName}  ${r.qty}份', style: const TextStyle(fontSize: 14)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('效期 ${fmtDT(r.expireAt)}', style: const TextStyle(fontSize: 12)),
            Text(
              '录入 ${fmtDT(r.scannedAt)}${r.location.isNotEmpty ? ' · ${r.location}' : ''}'
              '${r.status == 'done' && r.doneAct.isNotEmpty ? ' · 处理：${r.doneAct}${r.doneBy.isNotEmpty ? '（${r.doneBy}）' : ''}' : ''}',
              style: const TextStyle(fontSize: 11.5, color: Colors.black45),
            ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(recordStatusLabel(r),
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: color)),
            const SizedBox(width: 2),
            IconButton(
              icon: const Icon(Icons.delete_outline, size: 20),
              tooltip: '删除记录',
              color: Colors.black38,
              visualDensity: VisualDensity.compact,
              onPressed: () => _confirmDelete(r),
            ),
          ],
        ),
        onTap: () => showDoneSheet(context, r),
      ),
    );
  }

  /// 删除记录（任何状态都可删：在库 / 已处理 / 打烊清理 / 异常），删除前确认
  Future<void> _confirmDelete(ExpiryRecord r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('删除这条记录？'),
        content: Text(
          '${r.materialName} · ${r.qty} 份\n效期 ${fmtDT(r.expireAt)} · ${recordStatusLabel(r)}\n删除后不可恢复，历史物料里也不再显示。',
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
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(store.lastSaveError == null ? '已删除：$name' : '删除后写盘失败：${store.lastSaveError}')));
  }
}
