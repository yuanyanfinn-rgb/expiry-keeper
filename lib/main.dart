import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'models.dart';
import 'pages.dart';
import 'scan.dart';
import 'store.dart';
import 'ui/app_ui.dart';
import 'ui/liquid.dart';
import 'ui/liquid_shader.dart';
import 'ui/tokens.dart';

/// 界面显示的版本（发版时与 pubspec.yaml 的 version 同步）
const kAppVersion = '1.30.0';

final store = Store();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await store.load();
  await initLiquidShaders();
  runApp(const ExpiryApp());
}

const kExpired = AppStatus.expired;
const kUrgent = AppStatus.urgent;
const kSoon = AppStatus.soon;
const kOk = AppStatus.ok;

/// 状态色（浅色基准值）；界面上取当前外观下的可读值请用 [statusColor]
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

Color statusColor(BuildContext context, Bucket b) =>
    AppColors.status(context, bucketColor(b));

ThemeData _appTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final bg = dark ? AppColors.pageDark : AppColors.pageLight;
  final fg = dark ? AppColors.textDark : AppColors.textLight;
  final brand = dark ? AppColors.brandDark : AppColors.brandLight;
  final scheme = ColorScheme.fromSeed(
          seedColor: AppColors.brandLight, brightness: brightness)
      .copyWith(primary: brand, surface: bg);
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: brand,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      iconTheme: IconThemeData(color: brand, size: 24),
      titleTextStyle:
          TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: fg),
    ),
    textSelectionTheme: TextSelectionThemeData(cursorColor: brand),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? const Color(0xFF2C3037) : const Color(0xFF1F2329),
      contentTextStyle:
          const TextStyle(fontSize: 14, color: Colors.white, height: 1.35),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      insetPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
    ),
  );
}

class ExpiryApp extends StatelessWidget {
  const ExpiryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '古茗效期',
      debugShowCheckedModeBanner: false,
      // 界面文案固定简体中文（系统组件、文本选择菜单、提示等同步中文化）
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // 浅/深色跟随系统（Apple：不给 App 内单独的外观开关）
      theme: _appTheme(Brightness.light),
      darkTheme: _appTheme(Brightness.dark),
      themeMode: ThemeMode.system,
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
        icon: Icons.qr_code_scanner_rounded,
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
                  activeIcon: Icons.home_rounded,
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
                  activeIcon: Icons.inventory_2_rounded,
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
                  activeIcon: Icons.receipt_long_rounded,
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
                  activeIcon: Icons.settings_rounded,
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
    final text2 = AppColors.text2(context);

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(store.shop.isEmpty ? '古茗效期' : store.shop,
                style: AppText.largeTitle
                    .copyWith(color: AppColors.text(context))),
            const SizedBox(height: 2),
            Text('扫码记录 · 到期提醒', style: AppText.sub.copyWith(color: text2)),
          ],
        ),
        actions: [
          LiquidIconButton(
            icon: Icons.edit_note_rounded,
            tooltip: '手动录入',
            onTap: () => showManualSheet(context),
          ),
        ],
        actionsPadding: const EdgeInsets.only(right: 14),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 128),
        children: [
          if (active.isNotEmpty) ...[
            EnterTransition(
                index: 0,
                child: _alertCard(context, expired, urgent, soon, active)),
            const SizedBox(height: 12),
          ],
          EnterTransition(index: 1, child: _statsGrid(context, expired, urgent, soon, ok)),
          const SizedBox(height: 14),
          if (active.isEmpty)
            AppEmptyState(
              icon: Icons.qr_code_scanner_rounded,
              title: '还没有在库记录',
              caption: '点底部「扫码」对准标签二维码\n扫不出来也可以手动录入',
              actions: [
                AppTextButton(
                    label: '手动录入',
                    emphasized: true,
                    onPressed: () => showManualSheet(context)),
              ],
            )
          else
            ..._grouped(context, g),
        ],
      ),
    );
  }

  List<Widget> _grouped(
      BuildContext context, Map<Bucket, List<ExpiryRecord>> g) {
    final out = <Widget>[];
    for (final b in Bucket.values) {
      final list = g[b]!;
      if (list.isEmpty) continue;
      out.add(Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 8, left: 2),
        child: Row(
          children: [
            Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                    color: statusColor(context, b), shape: BoxShape.circle)),
            const SizedBox(width: 8),
            Text(bucketLabel(b),
                style: AppText.subStrong
                    .copyWith(fontSize: 14, color: AppColors.text(context))),
            const SizedBox(width: 8),
            Text('${list.length} 件',
                style: AppText.sub.copyWith(color: AppColors.text3(context))),
          ],
        ),
      ));
      for (var k = 0; k < list.length; k++) {
        final r = list[k];
        out.add(EnterTransition(
          key: ValueKey('rec-${r.id}'),
          index: out.length,
          child: recordCard(context, r, b),
        ));
      }
    }
    return out;
  }

  /// 四档统计卡：大字号（Dynamic Type）下自动从 1×4 重排为 2×2，避免标签挤压换行
  Widget _statsGrid(
      BuildContext context, int expired, int urgent, int soon, int ok) {
    final textScale = MediaQuery.textScalerOf(context).scale(12) / 12;
    final cards = <Widget>[
      _stat(context, Bucket.expired, expired),
      _stat(context, Bucket.urgent, urgent),
      _stat(context, Bucket.soon, soon),
      _stat(context, Bucket.ok, ok),
    ];
    if (textScale > 1.25) {
      return Column(children: [
        Row(children: [
          Expanded(child: cards[0]),
          const SizedBox(width: 8),
          Expanded(child: cards[1])
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: cards[2]),
          const SizedBox(width: 8),
          Expanded(child: cards[3])
        ]),
      ]);
    }
    return Row(children: [
      Expanded(child: cards[0]),
      const SizedBox(width: 8),
      Expanded(child: cards[1]),
      const SizedBox(width: 8),
      Expanded(child: cards[2]),
      const SizedBox(width: 8),
      Expanded(child: cards[3]),
    ]);
  }

  /// 首页四档统计卡：点进去看该档下的物料明细（按后厨/前台/未分类分组）
  Widget _stat(BuildContext context, Bucket b, int n) {
    final color = statusColor(context, b);
    return Semantics(
      button: true,
      label: '${bucketLabel(b)} $n 件',
      child: Pressable(
        onTap: () {
          Navigator.of(context).push(appPageRoute(BucketDetailPage(bucket: b)));
        },
        scale: 0.97,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.card(context),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.line(context)),
          ),
          child: Column(
            children: [
              CountUp(
                value: n,
                style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: n == 0 ? AppColors.text3(context) : color),
              ),
              const SizedBox(height: 1),
              Text(bucketLabel(b),
                  style: AppText.caption
                      .copyWith(color: AppColors.text2(context))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _alertCard(BuildContext context, int expired, int urgent, int soon,
      List<ExpiryRecord> active) {
    if (active.isEmpty) return const SizedBox.shrink();
    Color base;
    IconData icon;
    String text;
    if (expired > 0) {
      base = kExpired;
      icon = Icons.error_outline_rounded;
      text = '$expired 件已过期${urgent > 0 ? '，另有 $urgent 件 24 小时内到期' : ''}，请立即处理';
    } else if (urgent > 0) {
      base = kUrgent;
      icon = Icons.schedule_rounded;
      final n = active.first;
      text =
          '$urgent 件将在 24 小时内到期，最近一件「${n.materialName}」${fmtRest(n.expireAt - DateTime.now().millisecondsSinceEpoch)}';
    } else if (soon > 0) {
      base = kSoon;
      icon = Icons.info_outline_rounded;
      text = '有 $soon 件将在 3 天内到期';
    } else {
      base = kOk;
      icon = Icons.check_circle_outline_rounded;
      text = '在库 ${active.length} 件全部正常，无临期';
    }
    final fg = AppColors.status(context, base);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.statusTint(context, base),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: fg),
          const SizedBox(width: 9),
          Expanded(
              child: Text(text,
                  style: TextStyle(
                      fontSize: 14,
                      color: fg,
                      height: 1.4,
                      fontWeight: FontWeight.w500))),
        ],
      ),
    );
  }
}
