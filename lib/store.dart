/// 数据仓库：统一读写 + 业务操作。持久化用 SharedPreferences（本地，离线可用）。
library;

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
const kSeedRevision = 2;

class Store extends ChangeNotifier {
  List<MaterialItem> materials = [];
  List<ExpiryRecord> records = [];
  String shop = '';
  String operator = '';
  int warn1 = 24;
  int warn2 = 72;
  String lastLoc = '';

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
        final st = (j['settings'] ?? {}) as Map<String, dynamic>;
        shop = (st['shop'] ?? '').toString();
        operator = (st['operator'] ?? '').toString();
        warn1 = numOr(st['warn1'], 24);
        warn2 = numOr(st['warn2'], 72);
        lastLoc = (st['lastLoc'] ?? '').toString();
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
  }

  /// 把「过期前 2 分钟」的提醒清单发给原生去排闹钟（Android）。
  /// 非 Android / 测试环境没有该通道（MissingPluginException）→ 静默忽略。
  Future<void> _syncReminders() async {
    if (!Platform.isAndroid) return; // 测试在 macOS 跑 / iOS 无该通道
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
            materialCode: (e['code'] ?? '').trim(),
          ))
      .where((m) => m.name.isNotEmpty && m.materialCode.isNotEmpty)
      .toList();

  /// 把内置物料清单补进当前物料库（幂等，升级时自动补齐）：
  /// - 已有【同物料码】→ 跳过
  /// - 已有【同名但没填码】→ 补上物料码（旧数据迁移）
  /// - 否则 → 新增
  void _mergeSeedMaterials() {
    for (final e in kSeedMaterials) {
      final name = (e['name'] ?? '').trim();
      final code = (e['code'] ?? '').trim();
      if (name.isEmpty || code.isEmpty) continue;
      if (materialByCode(code) != null) continue;

      MaterialItem? same;
      for (final m in materials) {
        if (m.name == name) {
          same = m;
          break;
        }
      }
      if (same != null) {
        if (same.materialCode.trim().isEmpty) same.materialCode = code;
        continue;
      }
      materials.add(MaterialItem(id: _uid(), name: name, materialCode: code));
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
      final ok = await sp.setString(
        _kStoreKey,
        encodeState(materials, records, {
          'shop': shop,
          'operator': operator,
          'warn1': warn1,
          'warn2': warn2,
          'lastLoc': lastLoc,
        }),
      );
      await sp.setBool(_kInitKey, true);
      lastSaveError = ok ? null : 'setString 返回 false';
      if (ok) await _syncReminders();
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

  void markDone(ExpiryRecord r, {String act = '已用掉', String by = '', String note = ''}) {
    r.status = 'done';
    r.doneAt = DateTime.now().millisecondsSinceEpoch;
    r.doneAct = act;
    r.doneBy = by;
    if (note.isNotEmpty) r.note = note;
    save();
    notifyListeners();
  }

  void restoreActive(ExpiryRecord r) {
    r.status = 'active';
    r.doneAt = 0;
    r.doneBy = '';
    r.doneAct = '';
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
