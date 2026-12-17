import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'models.dart';
import 'pages.dart';
import 'scan.dart';
import 'store.dart';
import 'ui/liquid.dart';
import 'ui/liquid_shader.dart';

/// 界面显示的版本（发版时与 pubspec.yaml 的 version 同步）
const kAppVersion = '1.23.2';

final store = Store();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await store.load();
  await initLiquidShaders();
  runApp(const ExpiryApp());
}

const kExpired = Color(0xFFCF3726);
const kUrgent = Color(0xFFD97706);
const kSoon = Color(0xFF2563C9);
const kOk = Color(0xFF1F8A4C);

Color bucketColor(Bucket b) {
  switch (b) {
    case Bucket.expired:
      return kExpired;
    case Bucket.urgent:
      return kUrgent;
    case Bucket.soon:
      return kSoon;
    case Bucket.ok:
      return kOk;
  }
}

class ExpiryApp extends StatelessWidget {
  const ExpiryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '古茗效期',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF1A6DD6),
        scaffoldBackgroundColor: const Color(0xFFF4F5F7),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFF4F5F7),
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
        ),
      ),
      home: const RootPage(),
    );
  }
}

class RootPage extends StatefulWidget {
  const RootPage({super.key});
  @override
  State<RootPage> createState() => _RootPageState();
}

class _RootPageState extends State<RootPage> with WidgetsBindingObserver {
  int index = 0;

  // 点击过期通知进入 → 直接弹出该物料的处理界面（原生 expiry/launch 通道）
  static const MethodChannel _launch = MethodChannel('expiry/launch');
  String? _lastOpenedRecordId;
  bool _doneSheetOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _launch.setMethodCallHandler((call) async {
      if (call.method == 'openRecord') {
        final id = call.arguments?.toString() ?? '';
        if (id.isNotEmpty) _openRecordById(id);
      }
      return null;
    });
    _takePendingRecord();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 回到前台：同步原生在后台的改动（如打烊自动清理）+ 补清理 / 重排定时
    if (state == AppLifecycleState.resumed) store.onResume();
  }

  /// 冷启动：点通知进来时 record id 暂存在原生侧，Dart 准备好后取一次（取完清除）
  Future<void> _takePendingRecord() async {
    try {
      final id = await _launch.invokeMethod<String>('takePendingRecord');
      if (id != null && id.isNotEmpty) _openRecordById(id);
    } catch (_) {
      // 非 Android / 测试环境没有该通道
    }
  }

  /// 按 record id 找到记录并弹出「处理记录」弹层
  void _openRecordById(String id) {
    if (_doneSheetOpen || _lastOpenedRecordId == id) return;
    ExpiryRecord? found;
    for (final r in store.records) {
      if (r.id == id) {
        found = r;
        break;
      }
    }
    if (found == null) return; // 记录已删除/清空
    final ExpiryRecord target = found;
    _lastOpenedRecordId = id;
    _doneSheetOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        _doneSheetOpen = false;
        return;
      }
      try {
        await showDoneSheet(context, target);
      } finally {
        _doneSheetOpen = false;
      }
    });
    // addPostFrameCallback 本身不调度帧：App 空闲（无动画/滚动）时不会自动有下一帧，
    // 必须主动请求一帧，否则处理界面要等到下一次界面刷新才弹（测试环境直接不弹）
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // IndexedStack 保留四个页面的 State（滚动位置、台帐筛选等），
      // 且每次 store 通知都会重建 —— 不能用 const 列表，否则实例相同会被跳过
      body: AnimatedBuilder(
        animation: store,
        builder: (_, __) => FadeStack(
          index: index,
          // 注意：这里故意不用 const。const 构造每次返回同一个实例，
          // Flutter 判定 widget 未变会跳过 rebuild，导致数据改了界面不刷新
          // （v1.3 修过的 bug，别“优化”回去）。
          // ignore: prefer_const_literals_to_create_immutables
          children: [
            // ignore: prefer_const_constructors
            HomePage(),
            // ignore: prefer_const_constructors
            MaterialsPage(),
            // ignore: prefer_const_constructors
            LogPage(),
            // ignore: prefer_const_constructors
            SettingsPage(),
          ],
        ),
      ),
      floatingActionButton: LiquidFab(
        icon: Icons.qr_code_scanner,
        tooltip: '扫码',
        onTap: () => startScanFlow(context),
      ),
      // 液态玻璃导航：4 个独立玻璃胶囊 + 中间给扫码 FAB 留空
      extendBody: true,
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          child: Row(
            children: [
              Expanded(
                child: LiquidTab(
                  key: const ValueKey('nav-0'),
                  icon: Icons.home_outlined,
                  activeIcon: Icons.home,
                  label: '首页',
                  selected: index == 0,
                  onTap: () => setState(() => index = 0),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: LiquidTab(
                  key: const ValueKey('nav-1'),
                  icon: Icons.inventory_2_outlined,
                  activeIcon: Icons.inventory_2,
                  label: '物料',
                  selected: index == 1,
                  onTap: () => setState(() => index = 1),
                ),
              ),
              const SizedBox(width: 68),
              Expanded(
                child: LiquidTab(
                  key: const ValueKey('nav-2'),
                  icon: Icons.receipt_long_outlined,
                  activeIcon: Icons.receipt_long,
                  label: '台帐',
                  selected: index == 2,
                  onTap: () => setState(() => index = 2),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: LiquidTab(
                  key: const ValueKey('nav-3'),
                  icon: Icons.settings_outlined,
                  activeIcon: Icons.settings,
                  label: '设置',
                  selected: index == 3,
                  onTap: () => setState(() => index = 3),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final g = store.groupActive();
    final active = store.active;
    final expired = g[Bucket.expired]!.length;
    final urgent = g[Bucket.urgent]!.length;
    final soon = g[Bucket.soon]!.length;
    final ok = g[Bucket.ok]!.length;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(store.shop.isEmpty ? '古茗效期' : store.shop,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            const Text('扫码记录 · 到期提醒',
                style: TextStyle(fontSize: 11, color: Colors.black54)),
          ],
        ),
        actions: [
          LiquidIconButton(
            icon: Icons.edit_note,
            tooltip: '手动录入',
            onTap: () => showManualSheet(context),
          ),
        ],
        actionsPadding: const EdgeInsets.only(right: 14),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 120),
        children: [
          EnterTransition(index: 0, child: _alertCard(expired, urgent, soon, active)),
          const SizedBox(height: 12),
          Row(
            children: [
              _stat('已过期', expired, kExpired),
              const SizedBox(width: 8),
              _stat('24 小时内', urgent, kUrgent),
              const SizedBox(width: 8),
              _stat('3 天内', soon, kSoon),
              const SizedBox(width: 8),
              _stat('正常', ok, kOk),
            ],
          ),
          const SizedBox(height: 14),
          if (active.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Column(
                children: [
                  Text('还没有在库记录',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                  SizedBox(height: 6),
                  Text('点右下角「扫码」，对准标签上的二维码',
                      style: TextStyle(fontSize: 13, color: Colors.black45)),
                ],
              ),
            )
          else
            ..._grouped(context, g),
        ],
      ),
    );
  }

  List<Widget> _grouped(BuildContext context, Map<Bucket, List<ExpiryRecord>> g) {
    final out = <Widget>[];
    for (final b in Bucket.values) {
      final list = g[b]!;
      if (list.isEmpty) continue;
      out.add(Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 6, left: 2),
        child: Row(
          children: [
            Container(width: 8, height: 8, decoration: BoxDecoration(color: bucketColor(b), shape: BoxShape.circle)),
            const SizedBox(width: 8),
            Text(bucketLabel(b), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(width: 8),
            Text('${list.length} 件', style: const TextStyle(fontSize: 12, color: Colors.black45)),
          ],
        ),
      ));
      for (var k = 0; k < list.length; k++) {
        final r = list[k];
        out.add(EnterTransition(
          key: ValueKey('rec-${r.id}'),
          index: out.length,
          child: _recordCard(context, r, b),
        ));
      }
    }
    return out;
  }

  Widget _recordCard(BuildContext context, ExpiryRecord r, Bucket b) {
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

  Widget _stat(String label, int n, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
        ),
        child: Column(
          children: [
            CountUp(value: n, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: n == 0 ? Colors.black26 : color)),
            Text(label, style: const TextStyle(fontSize: 11, color: Colors.black45)),
          ],
        ),
      ),
    );
  }

  Widget _alertCard(int expired, int urgent, int soon, List<ExpiryRecord> active) {
    if (active.isEmpty) return const SizedBox.shrink();
    Color bg;
    Color fg;
    IconData icon;
    String text;
    if (expired > 0) {
      bg = const Color(0xFFFDECEA);
      fg = kExpired;
      icon = Icons.error_outline;
      text = '$expired 件已过期${urgent > 0 ? '，另有 $urgent 件 24 小时内到期' : ''}，请立即处理';
    } else if (urgent > 0) {
      bg = const Color(0xFFFEF3E2);
      fg = kUrgent;
      icon = Icons.schedule;
      final n = active.first;
      text = '$urgent 件将在 24 小时内到期，最近一件「${n.materialName}」${fmtRest(n.expireAt - DateTime.now().millisecondsSinceEpoch)}';
    } else if (soon > 0) {
      bg = const Color(0xFFE8F0FD);
      fg = kSoon;
      icon = Icons.info_outline;
      text = '有 $soon 件将在 3 天内到期';
    } else {
      bg = const Color(0xFFE7F6EC);
      fg = kOk;
      icon = Icons.check_circle_outline;
      text = '在库 ${active.length} 件全部正常，无临期';
    }
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 19, color: fg),
          const SizedBox(width: 9),
          Expanded(child: Text(text, style: TextStyle(fontSize: 13.5, color: fg, height: 1.45))),
        ],
      ),
    );
  }
}
