import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'main.dart';
import 'models.dart';
import 'scan.dart';
import 'ui/app_ui.dart';
import 'ui/liquid.dart';
import 'ui/tokens.dart';

/// 在库记录卡（首页与「分档明细」共用）：左侧状态色条 + 物料名 + 倒计时 + 处理按钮
Widget recordCard(BuildContext context, ExpiryRecord r, Bucket b) {
  final base = bucketColor(b);
  final color = AppColors.status(context, base);
  final rest = r.expireAt - DateTime.now().millisecondsSinceEpoch;
  return AppCard(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
    onTap: () => showDoneSheet(context, r),
    child: Row(
      children: [
        Container(
            width: 3,
            height: 46,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(r.materialName,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.bodyStrong.copyWith(fontSize: 16, color: AppColors.text(context))),
                  ),
                  const SizedBox(width: 6),
                  Text('${r.qty} 份', style: AppText.sub.copyWith(color: AppColors.text3(context))),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.statusTint(context, base),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(fmtRest(rest),
                        style: TextStyle(fontSize: 12.5, height: 1.25, color: color, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                  '效期 ${fmtDT(r.expireAt)}${r.location.isNotEmpty ? ' · ${r.location}' : ''}${r.operator.isNotEmpty ? ' · ${r.operator}' : ''}',
                  overflow: TextOverflow.ellipsis,
                  style: AppText.sub.copyWith(color: AppColors.text2(context))),
            ],
          ),
        ),
        const SizedBox(width: 6),
        LiquidButton(
          label: '处理',
          compact: true,
          expand: false,
          radius: 12,
          onTap: () => showDoneSheet(context, r),
        ),
      ],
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
        final base = bucketColor(bucket);
        final color = AppColors.status(context, base);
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
            padding: const EdgeInsets.only(top: 8, bottom: 8, left: 2),
            child: Row(
              children: [
                Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                const SizedBox(width: 8),
                Text(materialCategoryLabel(cat),
                    style: AppText.subStrong.copyWith(fontSize: 14, color: AppColors.text(context))),
                const SizedBox(width: 8),
                Text('${group.length} 件', style: AppText.sub.copyWith(color: AppColors.text3(context))),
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
                style: AppText.title.copyWith(color: AppColors.text(context))),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 32),
            children: [
              if (list.isEmpty)
                AppEmptyState(
                  icon: Icons.inbox_rounded,
                  title: '「${bucketLabel(bucket)}」下暂无在库物料',
                  caption: '扫入或录入的物料会按状态自动归到这一档',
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
        listChildren.add(_groupHeader(context, materialCategoryLabel(cat), group.length));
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
        toolbarHeight: 64,
        title: Text('物料', style: AppText.largeTitle.copyWith(color: AppColors.text(context))),
        actions: [
          LiquidIconGroup(items: [
            LiquidIconGroupItem(icon: Icons.playlist_add_rounded, tooltip: '批量导入', onTap: () => _import(context)),
            LiquidIconGroupItem(icon: Icons.add_rounded, tooltip: '新增', onTap: () => _edit(context, null)),
          ]),
        ],
        actionsPadding: const EdgeInsets.only(right: 12),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 2),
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
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 128),
              children: [
                if (all.isEmpty)
                  AppEmptyState(
                    icon: Icons.inventory_2_rounded,
                    title: '还没有物料',
                    caption: '点右上角「新增」，或把门店物料清单一次导入',
                    actions: [AppTextButton(label: '批量导入物料清单', emphasized: true, onPressed: () => _import(context))],
                  )
                else if (shown.isEmpty)
                  AppEmptyState(
                    icon: Icons.category_rounded,
                    title: '「$_filterLabel」下还没有物料',
                    caption: '点右上角「新增」时可选择分类；物料卡片里也能改分类',
                  )
                else
                  ...listChildren,
                const SizedBox(height: 8),
                LiquidButton(
                  label: '批量导入物料清单',
                  icon: Icons.playlist_add_rounded,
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

  Widget _groupHeader(BuildContext context, String title, int n) => Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 8, left: 2),
        child: Row(
          children: [
            Text(title,
                style: AppText.subStrong.copyWith(fontSize: 14, color: AppColors.text(context))),
            const SizedBox(width: 8),
            Text('$n 个', style: AppText.sub.copyWith(color: AppColors.text3(context))),
          ],
        ),
      );

  Widget _materialCard(BuildContext context, MaterialItem m, int index) {
    final inStock = store.records.where((r) => r.materialId == m.id && r.status == 'active').length;
    final sub = [
      m.materialCode.isEmpty ? '未填物料码' : '物料码 ${m.materialCode}',
      if (m.location.isNotEmpty) m.location,
      '在库 $inStock',
    ].join(' · ');
    return EnterTransition(
      key: ValueKey('mat-${m.id}'),
      index: index,
      child: AppCard(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
        onTap: () => _edit(context, m),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.name, style: AppText.bodyStrong.copyWith(fontSize: 15.5, color: AppColors.text(context))),
                  const SizedBox(height: 3),
                  Text(sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.sub.copyWith(color: AppColors.text2(context))),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.text3(context)),
          ],
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, MaterialItem? m) async {
    await showMaterialEditor(context, material: m);
  }

  Future<void> _import(BuildContext context) async {
    final ctrl = TextEditingController();
    await showAppModal(context, (ctx, setSt) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          appModalHeader(ctx, '批量导入物料'),
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 10),
            child: Text('每行一个物料，格式「名称」或「名称,物料码」\n例如：新奶C,1704069127987780281',
                style: AppText.sub.copyWith(color: AppColors.text2(ctx), height: 1.5)),
          ),
          AppTextField(
            controller: ctrl,
            maxLines: 8,
            hint: '新奶C,1704069127987780281\n咖啡豆,1704069127987780401',
          ),
          const SizedBox(height: 16),
          AppPrimaryButton(
            label: '导入',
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
              if (added > 0) HapticFeedback.lightImpact();
              Navigator.pop(ctx);
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('新增 $added 个物料')));
            },
          ),
        ],
      );
    });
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
        toolbarHeight: 64,
        title: Text('台帐', style: AppText.largeTitle.copyWith(color: AppColors.text(context))),
        actions: [
          LiquidIconGroup(items: [
            LiquidIconGroupItem(
              icon: Icons.history_rounded,
              tooltip: '历史物料',
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HistoryPage())),
            ),
            LiquidIconGroupItem(
              icon: Icons.ios_share_rounded,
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
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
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
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 128),
              children: [
                if (list.isEmpty)
                  AppEmptyState(
                    icon: Icons.receipt_long_rounded,
                    title: filter == 'active' ? '还没有在库记录' : '这里还没有记录',
                    caption: filter == 'active'
                        ? '扫入或手动录入的物料会出现在这里'
                        : '切换到「在库」看看已录入的物料',
                    actions: filter == 'active'
                        ? [
                            AppTextButton(
                                label: '去扫码', emphasized: true, onPressed: () => startScanFlow(context))
                          ]
                        : const [],
                  ),
                for (var i = 0; i < list.length; i++)
                  EnterTransition(
                    key: ValueKey('log-${list[i].id}'),
                    index: i,
                    child: _logCard(context, list[i], now),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _logCard(BuildContext context, ExpiryRecord r, int now) {
    final Color statusText;
    if (r.status == 'invalid') {
      statusText = AppColors.status(context, kUrgent);
    } else if (r.status != 'done' && r.expireAt <= now) {
      statusText = AppColors.status(context, kExpired);
    } else if (r.status == 'done') {
      statusText = AppColors.text2(context);
    } else {
      statusText = AppColors.status(context, bucketColor(bucketOf(r.expireAt)));
    }
    final line2 = r.status == 'done'
        ? '效期 ${fmtShort(r.expireAt)} · 已处理'
        : r.status == 'invalid'
            ? '效期缺失 · 数据异常'
            : '效期 ${fmtShort(r.expireAt)} · ${fmtRest(r.expireAt - now)}';
    return AppCard(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      onTap: () => showDoneSheet(context, r),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(r.materialName,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.bodyStrong.copyWith(fontSize: 15.5, color: AppColors.text(context))),
                    ),
                    const SizedBox(width: 6),
                    Text('${r.qty} 份', style: AppText.sub.copyWith(color: AppColors.text3(context))),
                  ],
                ),
                const SizedBox(height: 3),
                Text(line2, style: AppText.sub.copyWith(color: statusText)),
                const SizedBox(height: 2),
                Text('${r.operator.isEmpty ? '' : '${r.operator} · '}${fmtShort(r.scannedAt)} 录入',
                    style: AppText.caption.copyWith(color: AppColors.text3(context))),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.text3(context)),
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
      appBar: AppBar(
        toolbarHeight: 64,
        title: Text('设置', style: AppText.largeTitle.copyWith(color: AppColors.text(context))),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 128),
        children: [
          const AppSectionLabel('门店', padding: EdgeInsets.fromLTRB(4, 6, 4, 8)),
          AppGroup(children: [
            AppGroupRow(
                title: '店名',
                subtitle: store.shop.isEmpty ? '未设置' : store.shop,
                onTap: () => _editText(context, '店名', store.shop, (v) {
                      store.shop = v;
                    })),
            AppGroupRow(
                title: '默认操作人',
                subtitle: store.operator.isEmpty ? '未设置' : store.operator,
                onTap: () => _editText(context, '默认操作人', store.operator, (v) {
                      store.operator = v;
                    })),
            AppGroupRow(
                title: '每日营业开始时间',
                subtitle: '${_hm(store.openH, store.openM)} · 营业前到期的物料在打烊时一并清理',
                onTap: () => _pickOpenTime(context)),
            AppGroupRow(
                title: '每日打烊时间',
                subtitle: '${_hm(store.closeH, store.closeM)} · 打烊时自动清理到次日 ${_hm(store.openH, store.openM)} 营业前到期的在库物料',
                onTap: () => _pickCloseTime(context)),
          ]),
          const AppSectionLabel('提醒'),
          AppGroup(children: [
            AppGroupRow(
                title: '24 小时提醒',
                subtitle: '提前 ${store.warn1} 小时进入「24 小时内」',
                onTap: () => _editNum(context, '24 小时提醒（小时）', store.warn1, (v) {
                      store.warn1 = v;
                    })),
            AppGroupRow(
                title: '3 天提醒',
                subtitle: '提前 ${store.warn2} 小时进入「3 天内」',
                onTap: () => _editNum(context, '3 天提醒（小时）', store.warn2, (v) {
                      store.warn2 = v;
                    })),
          ]),
          const AppSectionLabel('数据'),
          AppGroup(children: [
            AppGroupRow(
                title: '隔天到期物料导出',
                subtitle: '只导出 3 天内到期的在库物料（不含 24 小时内），复制到剪贴板',
                onTap: () async {
                  final soon = filterExpiringWithin(store.records, fromHours: store.warn1, hours: store.warn2);
                  await copyToClipboard(recordsToCsv(soon));
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text('已复制 ${soon.length} 条 3 天内到期物料')));
                }),
            AppGroupRow(
                title: '清理异常记录',
                subtitle: '效期缺失或损坏、无法判断的条目（${store.invalidCount} 条）',
                onTap: () {
                  if (store.invalidCount == 0) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(const SnackBar(content: Text('没有异常记录')));
                    return;
                  }
                  store.removeInvalid();
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已清理')));
                }),
          ]),
          const AppSectionLabel('关于'),
          AppCard(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('古茗效期 v$kAppVersion',
                    style: AppText.bodyStrong.copyWith(fontSize: 15.5, color: AppColors.text(context))),
                const SizedBox(height: 6),
                Text('作者：元言', style: AppText.sub.copyWith(color: AppColors.text(context), fontSize: 14)),
                const SizedBox(height: 2),
                Text('抖音号：hanhaolin215', style: AppText.sub.copyWith(color: AppColors.text2(context))),
                const SizedBox(height: 8),
                Text('数据存在本机，不上传服务器。共 ${store.records.length} 条记录、${store.materials.length} 个物料。',
                    style: AppText.caption.copyWith(color: AppColors.text3(context), height: 1.45)),
              ],
            ),
          ),
        ],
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
    await showAppModal(context, (ctx, setSt) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          appModalHeader(ctx, title),
          AppTextField(controller: c, autofocus: true),
          const SizedBox(height: 16),
          AppPrimaryButton(
            label: '保存',
            onPressed: () {
              onSave(c.text.trim());
              store.save();
              store.refresh();
              Navigator.pop(ctx);
            },
          ),
        ],
      );
    });
  }

  Future<void> _editNum(BuildContext context, String title, int init, void Function(int) onSave) async {
    final c = TextEditingController(text: '$init');
    await showAppModal(context, (ctx, setSt) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          appModalHeader(ctx, title),
          AppTextField(controller: c, keyboardType: TextInputType.number, autofocus: true),
          const SizedBox(height: 16),
          AppPrimaryButton(
            label: '保存',
            onPressed: () {
              final v = int.tryParse(c.text) ?? init;
              if (v > 0) onSave(v);
              store.save();
              store.refresh();
              Navigator.pop(ctx);
            },
          ),
        ],
      );
    });
  }
}

/// 新增/编辑物料弹窗（物料页与扫码建档共用）。
/// presetCode：扫码时发现的未建档**物料码**（第 1 段），预填进去。
/// 返回 true 表示已保存落盘。
Future<bool> showMaterialEditor(
  BuildContext context, {
  MaterialItem? material,
  String? presetCode,
}) async {
  final target = material ?? store.newMaterial();
  final nameCtrl = TextEditingController(text: material?.name ?? '');
  final codeCtrl = TextEditingController(text: material?.materialCode ?? (presetCode ?? ''));
  var category = normalizeMaterialCategory(material?.category);
  final locCtrl = TextEditingController(text: material?.location ?? '');
  var saved = false;

  await showAppModal(
    context,
    barrierDismissible: false,
    (ctx, setSt) {
      final title = presetCode != null
          ? '新建物料 · 物料码 $presetCode'
          : (material == null ? '新增物料' : '编辑物料');
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          appModalHeader(ctx, title),
          if (presetCode != null)
            Padding(
              padding: const EdgeInsets.only(left: 2, bottom: 12),
              child: Text('这个物料码的标签已入账，起个名字就能对上号',
                  style: AppText.sub.copyWith(color: AppColors.text2(ctx), height: 1.45)),
            ),
          AppTextField(label: '名称（必填）', controller: nameCtrl, autofocus: true),
          const SizedBox(height: 12),
          AppTextField(
            label: '物料码（二维码第 1 段）',
            controller: codeCtrl,
            hint: '例如 1704069127987780281',
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 12),
          AppDropdown<String>(
            label: '分类',
            value: category,
            items: const [
              MapEntry(kMaterialCatNone, '未分类'),
              MapEntry(kMaterialCatKitchen, kMaterialCatKitchen),
              MapEntry(kMaterialCatFront, kMaterialCatFront),
            ],
            onChanged: (v) => setSt(() => category = normalizeMaterialCategory(v)),
          ),
          const SizedBox(height: 12),
          AppTextField(label: '默认存放位置（可选）', controller: locCtrl),
          const SizedBox(height: 18),
          AppPrimaryButton(
            label: '保存',
            onPressed: () async {
              final name = nameCtrl.text.trim();
              if (name.isEmpty) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('名称不能为空')));
                return;
              }
              target.name = name;
              target.materialCode = codeCtrl.text.trim();
              target.category = normalizeMaterialCategory(category);
              target.location = locCtrl.text.trim();
              await store.upsertMaterial(target);
              if (!ctx.mounted) return;
              saved = true;
              HapticFeedback.mediumImpact();
              Navigator.pop(ctx);
              if (!context.mounted) return;
              final err = store.lastSaveError;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(err == null
                      ? (material == null ? '已新增：$name' : '已保存：$name')
                      : '保存到本机失败：$err')));
            },
          ),
          if (material != null) ...[
            const SizedBox(height: 4),
            AppTextButton(
              label: '删除物料',
              destructive: true,
              onPressed: () async {
                final ok = await showAppAlert(
                  ctx,
                  title: '删除「${material.name}」？',
                  message: '历史记录会保留，但不再归到这个物料下。',
                  confirmText: '删除',
                  destructive: true,
                );
                if (!ok || !ctx.mounted) return;
                final nm = material.name;
                await store.deleteMaterial(material.id);
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                if (!context.mounted) return;
                final err = store.lastSaveError;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(err == null ? '已删除：$nm' : '删除后写盘失败：$err')));
              },
            ),
          ],
        ],
      );
    },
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

  Color _statusColor(BuildContext context, ExpiryRecord r) {
    switch (r.status) {
      case 'cleared':
        return AppColors.text3(context);
      case 'done':
        return AppColors.status(context, kOk);
      case 'invalid':
        return AppColors.status(context, kUrgent);
    }
    return AppColors.status(context, bucketColor(bucketOf(r.expireAt)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('历史物料', style: AppText.title.copyWith(color: AppColors.text(context))),
      ),
      body: AnimatedBuilder(
        animation: store,
        builder: (context, _) {
          final list = store.historyOf(day, byExpire: mode == 'expire');
          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 2),
              child: Row(children: [
                LiquidIconButton(icon: Icons.chevron_left_rounded, tooltip: '前一天', onTap: () => _shift(-1)),
                Expanded(
                  child: Semantics(
                    button: true,
                    label: '选择日期 ${_fmtDay(day)}',
                    excludeSemantics: true,
                    child: Pressable(
                    onTap: _pick,
                    scale: 0.98,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(children: [
                        Text(_fmtDay(day), style: AppText.title.copyWith(color: AppColors.text(context))),
                        const SizedBox(height: 2),
                        Text('点击选择日期 · 共 ${list.length} 条',
                            style: AppText.caption.copyWith(color: AppColors.text3(context))),
                      ]),
                    ),
                  ),
                  ),
                ),
                LiquidIconButton(icon: Icons.chevron_right_rounded, tooltip: '后一天', onTap: () => _shift(1)),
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
                  ? ListView(children: [
                      AppEmptyState(
                        icon: Icons.event_note_rounded,
                        title: '这一天没有物料记录',
                        caption: '试试切换日期，或切到「按效期日期」看看',
                      )
                    ])
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 40),
                      itemCount: list.length,
                      itemBuilder: (_, i) => _card(context, list[i]),
                    ),
            ),
          ]);
        },
      ),
    );
  }

  Widget _card(BuildContext context, ExpiryRecord r) {
    final color = _statusColor(context, r);
    final detail =
        '录入 ${fmtDT(r.scannedAt)}${r.location.isNotEmpty ? ' · ${r.location}' : ''}'
        '${r.status == 'done' && r.doneAct.isNotEmpty ? ' · 处理：${r.doneAct}${r.doneBy.isNotEmpty ? '（${r.doneBy}）' : ''}' : ''}';
    return AppCard(
      margin: const EdgeInsets.only(bottom: 8),
      padding: EdgeInsets.zero,
      onTap: () => showDoneSheet(context, r),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 6, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(r.materialName,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.bodyStrong.copyWith(fontSize: 15.5, color: AppColors.text(context))),
                      ),
                      const SizedBox(width: 6),
                      Text('${r.qty} 份', style: AppText.sub.copyWith(color: AppColors.text3(context))),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text('效期 ${fmtDT(r.expireAt)}', style: AppText.sub.copyWith(color: AppColors.text(context))),
                  const SizedBox(height: 2),
                  Text(detail, style: AppText.caption.copyWith(color: AppColors.text3(context), height: 1.4)),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(recordStatusLabel(r),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color)),
                const SizedBox(height: 2),
                Semantics(
                  button: true,
                  label: '删除 ${r.materialName} 的记录',
                  excludeSemantics: true,
                  child: Pressable(
                    onTap: () => _confirmDelete(context, r),
                    scale: 0.9,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                      child: Center(
                        child: Icon(Icons.delete_outline_rounded, size: 21, color: AppColors.text3(context)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 删除记录（任何状态都可删：在库 / 已处理 / 打烊清理 / 异常），删除前确认
  Future<void> _confirmDelete(BuildContext context, ExpiryRecord r) async {
    final ok = await showAppAlert(
      context,
      title: '删除这条记录？',
      message: '${r.materialName} · ${r.qty} 份\n效期 ${fmtDT(r.expireAt)} · ${recordStatusLabel(r)}\n删除后不可恢复，历史物料里也不再显示。',
      confirmText: '删除',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    final name = r.materialName;
    await store.deleteRecord(r.id);
    HapticFeedback.lightImpact();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(store.lastSaveError == null ? '已删除：$name' : '删除后写盘失败：${store.lastSaveError}')));
  }
}
