/// 数据仓库：统一读写 + 业务操作。持久化用 SharedPreferences（本地，离线可用）。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'seed_materials.dart';

const _kStoreKey = 'expiry.v1';
const MethodChannel _notifyChannel = MethodChannel('expiry/notify');
const _kInitKey = 'expiry.initialized';
const _kSeedRevKey = 'expiry.seed.rev';
/// 内置物料清单版本：每次调整 seed_materials.dart 时 +1，触发老用户自动补全
const kSeedRevision = 4;

class Store extends ChangeNotifier {
  List<MaterialItem> materials = [];
  List<ExpiryRecord> records = [];
  String shop = '';
  String operator = '';
  int warn1 = 24;
  int warn2 = 72;
  String lastLoc = '';

  /// 每日打烊时间（门店打烊时刻）：到点自动清理「到次日营业前到期」的在库物料。
  /// 默认 21:00，可在 设置 → 每日打烊时间 修改。
  int closeH = 21;
  int closeM = 0;

  /// 每日营业开始时间：打烊清理的边界 = 下一次营业开始（如 7:00 营业、21:00 打烊，
  /// 则打烊时清理所有「明天 7:00 前到期」的在库物料；效期更长的如解冻生椰乳 3 天保留）。
  int openH = 7;
  int openM = 0;

  /// 已执行补清理到的「打烊时刻」毫秒时间戳（0 = 从未补过）。
  /// 用来保证同一次打烊只补清理一次：之后用户手动恢复为在库的记录不会被再次清掉。
  int lastCloseCleanupMs = 0;

  Timer? _closeTimer;

  /// 最近一次成功写入的 JSON（用于判断磁盘是否被外部/原生改过）
  String? _lastSavedJson;

  bool loading = true;

  /// 写盘失败原因（UI 可读，便于定位"重启后数据没变"这类问题）
  String? lastSaveError;
  String? lastLoadError;

  String _uid() {
    final r = Random();
    return '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${r.nextInt(99999).toRadixString(36)}';
  }

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    final initialized = sp.getBool(_kInitKey) ?? false;
    final raw = sp.getString(_kStoreKey);
    final hasStored = raw != null && raw.isNotEmpty;

    if (hasStored) {
      try {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        materials = ((j['materials'] ?? []) as List)
            .map((e) => MaterialItem.fromJson(e as Map<String, dynamic>))
            .toList();
        records = ((j['records'] ?? []) as List)
            .map((e) => ExpiryRecord.fromJson(e as Map<String, dynamic>))
            .toList();
        _applySettings(j);
        _lastSavedJson = raw;
        lastLoadError = null;
      } catch (e) {
        // 解析失败：保留空库但记下原因，不清盘、也不 seed，避免覆盖用户数据
        lastLoadError = e.toString();
        materials = [];
        records = [];
      }
    }

    // 关键：只有"磁盘上从来没有过记录、也没有初始化标记"时才灌示例物料。
    // 用户把物料删空后重启，绝不能重新出现 —— 那是明确的操作意图。
    if (!hasStored && !initialized && materials.isEmpty) {
      materials = _seed();
      await save();
    }

    // 内置物料清单补全（首次/升级各跑一次，幂等）
    final seedRev = sp.getInt(_kSeedRevKey) ?? 0;
    if (seedRev < kSeedRevision) {
      _mergeSeedMaterials();
      await sp.setInt(_kSeedRevKey, kSeedRevision);
      await save();
    }

    _normalize();
    loading = false;
    notifyListeners();
    // 启动时同步一次提醒（覆盖「老记录 / 启动前已有在库记录」的情况）
    _syncReminders();
    // 启动补清理（若已过今天打烊时间）+ 重排前台定时 / 原生每日打烊闹钟
    _maybeAutoCloseAndArm();
  }

  void _applySettings(Map<String, dynamic> j) {
    final st = (j['settings'] ?? {}) as Map<String, dynamic>;
    shop = (st['shop'] ?? '').toString();
    operator = (st['operator'] ?? '').toString();
    warn1 = numOr(st['warn1'], 24);
    warn2 = numOr(st['warn2'], 72);
    lastLoc = (st['lastLoc'] ?? '').toString();
    closeH = numOr(st['closeH'], 21);
    if (closeH < 0 || closeH > 23) closeH = 21;
    closeM = numOr(st['closeM'], 0);
    if (closeM < 0 || closeM > 59) closeM = 0;
    openH = numOr(st['openH'], 7);
    if (openH < 0 || openH > 23) openH = 7;
    lastCloseCleanupMs = numOr(st['lastCloseCleanupMs'], 0);
    openM = numOr(st['openM'], 0);
    if (openM < 0 || openM > 59) openM = 0;
  }

  /// 是否处于营业时间内（open ≤ t < close）
  bool inBusinessHours(DateTime t) {
    final open = DateTime(t.year, t.month, t.day, openH, openM);
    final close = DateTime(t.year, t.month, t.day, closeH, closeM);
    return !t.isBefore(open) && t.isBefore(close);
  }

  /// 打烊清理（也用于打烊后 / 次日营业前的启动补清理）：
  /// 边界 = **下一次营业开始**（通常是明天 openH:openM）。
  /// 把「在库（active）且 expireAt ≤ 边界」的记录标记为 status='cleared'（打烊清理）——
  /// 不物理删除：首页/台帐不再显示，但保留在数据里供「历史物料」按日期查询。
  ///
  /// 例：门店 07:00 营业、21:00 打烊（21:00 触发时边界 = 明天 07:00）：
  ///   - 今天 23:00 到期的珍珠（打烊后到期）→ 清理
  ///   - 明天 06:00 到期的物料（次晨营业前到期）→ 清理
  ///   - 今天已过期的 → 清理
  ///   - 解冻生椰乳效期 3 天（后天/大后天到期 ≥ 明天 07:00）→ 保留
  /// 若在营业时间内被显式调用：只清理已过期的（边界 = now）。
  /// 返回清理条数。
  int cleanupAtClose([DateTime? at]) {
    final now = at ?? DateTime.now();
    final openToday = DateTime(now.year, now.month, now.day, openH, openM);
    final closeToday = DateTime(now.year, now.month, now.day, closeH, closeM);
    final DateTime boundary;
    int? handledCloseMs; // 本次清理对应的「打烊时刻」，用于标记已处理
    final int cutoff; // 录入时间上限：只清「这次打烊前已录入」的记录，避免误清打烊后补录的
    if (now.isBefore(openToday)) {
      boundary = openToday; // 营业前（凌晨）→ 今天开门
      handledCloseMs = closeToday.subtract(const Duration(days: 1)).millisecondsSinceEpoch;
      cutoff = handledCloseMs;
    } else if (!now.isBefore(closeToday)) {
      boundary = openToday.add(const Duration(days: 1)); // 打烊后 → 明天开门
      handledCloseMs = closeToday.millisecondsSinceEpoch;
      cutoff = handledCloseMs;
    } else {
      boundary = now; // 营业时间内：只清已过期
      cutoff = now.millisecondsSinceEpoch;
    }
    final limit = boundary.millisecondsSinceEpoch;
    var n = 0;
    for (final r in records) {
      if (r.status == 'active' &&
          validTs(r.expireAt) &&
          r.expireAt <= limit &&
          (r.scannedAt <= 0 || r.scannedAt <= cutoff)) {
        r.status = 'cleared';
        n++;
      }
    }
    final markerNew = handledCloseMs != null && handledCloseMs > lastCloseCleanupMs;
    if (markerNew) lastCloseCleanupMs = handledCloseMs;
    if (n > 0) {
      save();
      notifyListeners();
    } else if (markerNew) {
      save(); // 只记下「这一次打烊已处理」，避免每次回前台重复补
    }
    return n;
  }

  /// 最近一次已经发生的打烊时刻（今天还没到打烊点则取昨天）
  DateTime _lastCloseAt(DateTime now) {
    final c = DateTime(now.year, now.month, now.day, closeH, closeM);
    return c.isAfter(now) ? c.subtract(const Duration(days: 1)) : c;
  }

  /// 某次打烊之后的下一个营业开始时刻（清理边界）
  DateTime _nextOpenAfter(DateTime closeAt) {
    var o = DateTime(closeAt.year, closeAt.month, closeAt.day, openH, openM);
    if (!o.isAfter(closeAt)) o = o.add(const Duration(days: 1));
    return o;
  }

  /// 补清理：原生打烊闹钟没送达（被系统清理 / 关机 / 应用被杀）时，
  /// 下次打开 App 或回到前台，把最近一次打烊本该清掉的记录补上。
  /// 只清「打烊前已录入且到期时间 ≤ 下次营业开始」的在库记录；
  /// 同一次打烊只补一次（lastCloseCleanupMs 记录），之后手动恢复的记录不会被再次清掉。
  int catchUpMissedClose([DateTime? nowArg]) {
    final now = nowArg ?? DateTime.now();
    final closeAt = _lastCloseAt(now);
    final closeMs = closeAt.millisecondsSinceEpoch;
    if (closeMs <= lastCloseCleanupMs) return 0;
    final boundary = _nextOpenAfter(closeAt).millisecondsSinceEpoch;
    var n = 0;
    for (final r in records) {
      if (r.status != 'active') continue;
      if (!validTs(r.expireAt) || r.expireAt > boundary) continue;
      if (r.scannedAt > 0 && r.scannedAt > closeMs) continue; // 打烊后补录的留给下一天
      r.status = 'cleared';
      n++;
    }
    lastCloseCleanupMs = closeMs;
    if (n > 0) {
      save();
      notifyListeners();
    } else {
      save(); // 落盘补清理标记
    }
    return n;
  }

  /// 历史物料：某个日期的所有记录（byExpire=false 按录入日期 scannedAt；true 按效期日期）。
  /// 含已处理 / 已打烊清理（cleared）的记录 —— 打烊清理只是归档标记，数据不丢。
  List<ExpiryRecord> historyOf(DateTime day, {bool byExpire = false}) {
    final list = records.where((r) {
      final t = byExpire ? r.expireAt : r.scannedAt;
      if (!validTs(t)) return false;
      final d = DateTime.fromMillisecondsSinceEpoch(t);
      return d.year == day.year && d.month == day.month && d.day == day.day;
    }).toList();
    list.sort((a, b) => byExpire
        ? a.expireAt.compareTo(b.expireAt)
        : b.scannedAt.compareTo(a.scannedAt));
    return list;
  }

  /// 原生提醒 / 打烊清理支持 Android 与 iOS（测试在 macOS 上跑，自动跳过）
  bool get _nativeRemindersSupported => Platform.isAndroid || Platform.isIOS;

  /// Android / iOS 生效：原生提醒 / 前台定时 / 启动补清理（测试在 macOS 上跑，自动跳过）
  Future<void> _maybeAutoCloseAndArm() async {
    if (!_nativeRemindersSupported) return;
    final now = DateTime.now();
    catchUpMissedClose(now); // 上次打烊闹钟没送达 → 先补齐
    // 仅非营业时间（打烊后 / 次日营业前）自动清理；营业时间内不自动清（过期记录留给店员手动处理）
    if (!inBusinessHours(now)) cleanupAtClose(now);
    _scheduleCloseTimer();
    await _syncCloseAlarm();
  }

  /// 前台定时：到打烊时刻自动清理一次（App 活着时不等原生闹钟）
  void _scheduleCloseTimer() {
    if (!_nativeRemindersSupported) return;
    _closeTimer?.cancel();
    final now = DateTime.now();
    var next = DateTime(now.year, now.month, now.day, closeH, closeM);
    if (!next.isAfter(now)) next = next.add(const Duration(days: 1));
    _closeTimer = Timer(next.difference(now), () {
      cleanupAtClose();
      _scheduleCloseTimer();
    });
  }

  /// 把打烊时间同步给原生（AlarmManager 每天打烊时刻触发清理 + 通知，App 不在也能删）
  Future<void> _syncCloseAlarm() async {
    if (!_nativeRemindersSupported) return;
    try {
      await _notifyChannel
          .invokeMethod('scheduleClose', {
            'hour': closeH,
            'minute': closeM,
            'openHour': openH,
            'openMinute': openM,
          })
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      // 原生没有该通道（旧版 / 测试）→ 仅靠前台定时与启动补清理
    }
  }

  /// App 回到前台：若磁盘被原生打烊清理改过，以磁盘为准重新载入；并补清理 / 重排定时
  Future<void> onResume() async {
    await reloadFromDiskIfChanged();
    await _maybeAutoCloseAndArm();
  }

  /// 磁盘数据与内存不一致时（原生在后台删过记录）以磁盘为准重新载入；不写盘、不 seed
  Future<void> reloadFromDiskIfChanged() async {
    if (loading) return;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.reload();
      final raw = sp.getString(_kStoreKey);
      if (raw == null || raw == _lastSavedJson) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      materials = ((j['materials'] ?? []) as List)
          .map((e) => MaterialItem.fromJson(e as Map<String, dynamic>))
          .toList();
      records = ((j['records'] ?? []) as List)
          .map((e) => ExpiryRecord.fromJson(e as Map<String, dynamic>))
          .toList();
      _applySettings(j);
      _lastSavedJson = raw;
      _normalize();
      notifyListeners();
    } catch (_) {
      // 读盘失败 / 格式异常：保留内存现状
    }
  }

  /// 把「过期前 2 分钟」的提醒清单发给原生去排闹钟 / 本地通知（Android / iOS）。
  /// 其他环境（测试在 macOS 跑）没有该通道（MissingPluginException）→ 静默忽略。
  Future<void> _syncReminders() async {
    if (!_nativeRemindersSupported) return;
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final items = <Map<String, Object>>[];
      for (final r in records) {
        if (r.status != 'active') continue;
        if (!validTs(r.expireAt) || r.expireAt <= now) continue; // 已过期不提醒
        final t = r.expireAt - 2 * 60 * 1000; // 过期前 2 分钟
        items.add({
          'id': r.id,
          'title': r.materialName,
          'at': t > now ? t : now + 1200, // 已进入 2 分钟窗口 → 尽快提醒
        });
      }
      await _notifyChannel.invokeMethod('schedule', {'items': items})
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      // 忽略：iOS / 测试环境没有原生通知通道
    }
  }

  List<MaterialItem> _seed() => kSeedMaterials
      .map((e) => MaterialItem(
            id: _uid(),
            name: (e['name'] ?? '').trim(),
            category: normalizeMaterialCategory(e['cat']),
            materialCode: (e['code'] ?? '').trim(),
          ))
      .where((m) => m.name.isNotEmpty && m.materialCode.isNotEmpty)
      .toList();

  /// 把内置物料清单补进当前物料库（幂等，升级时自动补齐）：
  /// - 已有【同物料码】→ 跳过；若该物料尚未分类，则补上清单里的默认分类（不覆盖用户已选分类）
  /// - 已有【同名但没填码】→ 补上物料码（旧数据迁移）
  /// - 否则 → 新增
  void _mergeSeedMaterials() {
    for (final e in kSeedMaterials) {
      final name = (e['name'] ?? '').trim();
      final code = (e['code'] ?? '').trim();
      final cat = normalizeMaterialCategory(e['cat']);
      if (name.isEmpty || code.isEmpty) continue;
      final existing = materialByCode(code);
      if (existing != null) {
        if (cat.isNotEmpty && existing.category.trim().isEmpty) {
          existing.category = cat;
        }
        continue;
      }

      MaterialItem? same;
      for (final m in materials) {
        if (m.name == name) {
          same = m;
          break;
        }
      }
      if (same != null) {
        if (same.materialCode.trim().isEmpty) same.materialCode = code;
        if (cat.isNotEmpty && same.category.trim().isEmpty) same.category = cat;
        continue;
      }
      materials.add(MaterialItem(id: _uid(), name: name, category: cat, materialCode: code));
    }
  }

  /// 清洗异常历史数据：效期读不出来的标为 invalid，从首页摘出去
  void _normalize() {
    var changed = false;
    for (final r in records) {
      if (!validTs(r.expireAt) && r.status != 'done' && r.status != 'invalid') {
        r.status = 'invalid';
        changed = true;
      }
      if (r.qty < 1) {
        r.qty = 1;
        changed = true;
      }
    }
    if (changed) save();
  }

  Future<bool> save() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final json = encodeState(materials, records, {
        'shop': shop,
        'operator': operator,
        'warn1': warn1,
        'warn2': warn2,
        'lastLoc': lastLoc,
        'closeH': closeH,
        'closeM': closeM,
        'openH': openH,
        'openM': openM,
        'lastCloseCleanupMs': lastCloseCleanupMs,
      });
      final ok = await sp.setString(_kStoreKey, json);
      await sp.setBool(_kInitKey, true);
      lastSaveError = ok ? null : 'setString 返回 false';
      if (ok) {
        _lastSavedJson = json;
        await _syncReminders();
        await _syncCloseAlarm();
        _scheduleCloseTimer();
      }
      return ok;
    } catch (e) {
      lastSaveError = e.toString();
      return false;
    }
  }

  MaterialItem? materialById(String id) {
    for (final m in materials) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// 按**物料码**认物（标签二维码第 1 段，如 1704069127987780281）。
  /// 注意：不是第 5 段的模板号 —— 模板号不唯一到物料。
  MaterialItem? materialByCode(String code) {
    final t = code.trim();
    if (t.isEmpty) return null;
    for (final m in materials) {
      if (m.materialCode.trim() == t) return m;
    }
    return null;
  }

  /// 查重按**整串二维码**（同一张标签重复扫）。不能用第 1 段：同一物料不同批次/效期
  /// 的标签第 1 段相同，按它查重会把正常的新标签误判成重复。
  ExpiryRecord? findDupRaw(String raw) {
    if (raw.isEmpty) return null;
    for (final r in records) {
      if (r.raw == raw && r.status != 'invalid') return r;
    }
    return null;
  }

  List<ExpiryRecord> get active =>
      records.where((r) => r.status == 'active').toList()
        ..sort((a, b) => a.expireAt.compareTo(b.expireAt));

  Map<Bucket, List<ExpiryRecord>> groupActive() {
    final g = <Bucket, List<ExpiryRecord>>{
      Bucket.expired: [],
      Bucket.urgent: [],
      Bucket.soon: [],
      Bucket.ok: [],
    };
    for (final r in active) {
      g[bucketOf(r.expireAt, warn1: warn1, warn2: warn2)]!.add(r);
    }
    for (final k in g.keys) {
      g[k]!.sort((a, b) => a.expireAt.compareTo(b.expireAt));
    }
    return g;
  }

  /// 连续扫码批量入库：一次落盘；按第 1 段「物料码」认物；未建档不自动建物料，只留占位名
  Future<int> addScannedRecords(List<ParsedCode> codes,
      {String location = '', String operatorName = ''}) async {
    var n = 0;
    for (final p in codes) {
      if (!p.ok) continue;
      final m = materialByCode(p.codeId);
      records.add(ExpiryRecord(
        id: _uid(),
        raw: p.raw,
        codeId: p.codeId,
        type: p.type,
        expireAt: p.expireAt,
        qty: p.qty < 1 ? 1 : p.qty,
        templateNo: p.templateNo,
        materialId: m?.id ?? '',
        materialName: m?.name ?? '未建档物料 ${p.codeId}',
        location: location,
        operator: operatorName,
        scannedAt: DateTime.now().millisecondsSinceEpoch,
        status: 'active',
      ));
      n++;
    }
    if (location.isNotEmpty) lastLoc = location;
    if (operatorName.isNotEmpty) operator = operatorName;
    refresh();
    await save();
    return n;
  }

  ExpiryRecord addManual({
    required String materialId,
    required int expireAt,
    int qty = 1,
    String location = '',
    String operatorName = '',
  }) {
    final m = materialById(materialId);
    final rec = ExpiryRecord(
      id: _uid(),
      raw: '(手动录入)',
      type: '2',
      expireAt: expireAt,
      qty: qty,
      templateNo: m?.templateNo ?? '',
      materialId: materialId,
      materialName: m?.name ?? '（未命名物料）',
      location: location,
      operator: operatorName,
      scannedAt: DateTime.now().millisecondsSinceEpoch,
      status: 'active',
    );
    records.add(rec);
    if (location.isNotEmpty) lastLoc = location;
    if (operatorName.isNotEmpty) operator = operatorName;
    save();
    notifyListeners();
    return rec;
  }

  ExpiryRecord? _recordById(String id) {
    for (final r in records) {
      if (r.id == id) return r;
    }
    return null;
  }

  void markDone(ExpiryRecord r, {String act = '已用掉', String by = '', String note = ''}) {
    final t = _recordById(r.id);
    if (t == null) return; // 记录已被打烊清理删除
    t.status = 'done';
    t.doneAt = DateTime.now().millisecondsSinceEpoch;
    t.doneAct = act;
    t.doneBy = by;
    if (note.isNotEmpty) t.note = note;
    save();
    notifyListeners();
  }

  void restoreActive(ExpiryRecord r) {
    final t = _recordById(r.id);
    if (t == null) return;
    t.status = 'active';
    t.doneAt = 0;
    t.doneBy = '';
    t.doneAct = '';
    save();
    notifyListeners();
  }

  Future<void> upsertMaterial(MaterialItem m) async {
    final i = materials.indexWhere((e) => e.id == m.id);
    if (i >= 0) {
      materials[i] = m;
    } else {
      materials.add(m);
    }
    for (final r in records) {
      if (r.materialId == m.id) {
        r.materialName = m.name;
      }
    }
    // 关键：这个物料码此前可能有「未建档」入账的记录，建档/补码后一并认领
    final code = m.materialCode.trim();
    if (code.isNotEmpty) {
      for (final r in records) {
        if (r.materialId.isEmpty && r.codeId.trim() == code) {
          r.materialId = m.id;
          r.materialName = m.name;
        }
      }
    }
    notifyListeners();
    await save();
  }

  Future<void> deleteMaterial(String id) async {
    materials.removeWhere((m) => m.id == id);
    notifyListeners();
    await save();
  }

  /// 对外通知界面刷新（notifyListeners 是 protected，外部不能直接调）
  void refresh() => notifyListeners();

  MaterialItem newMaterial() => MaterialItem(id: _uid(), name: '');

  void removeInvalid() {
    records.removeWhere((r) => r.status == 'invalid');
    save();
    notifyListeners();
  }

  /// 删除单条记录（物理删除，不可恢复）。在库 / 已处理 / 打烊清理 / 异常 都可删。
  Future<void> deleteRecord(String id) async {
    records.removeWhere((r) => r.id == id);
    notifyListeners();
    await save();
  }

  int get invalidCount => records.where((r) => r.status == 'invalid').length;

  /// 记录里出现过、但还没有物料认领的物料码（去重、保序）
  List<String> unboundCodesInRecords() {
    final out = <String>[];
    for (final r in records) {
      final code = r.codeId.trim();
      if (code.isEmpty) continue;
      if (materialByCode(code) != null) continue;
      if (!out.contains(code)) out.add(code);
    }
    return out;
  }
}
