/// 数据仓库：统一读写 + 业务操作。持久化用 SharedPreferences（本地，离线可用）。
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

const _kStoreKey = 'expiry.v1';
const _kInitKey = 'expiry.initialized';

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
    _normalize();
    loading = false;
    notifyListeners();
  }

  List<MaterialItem> _seed() => [
        MaterialItem(id: _uid(), name: '咖啡豆（开封）', category: '咖啡', templateNo: '083', location: '吧台'),
        MaterialItem(id: _uid(), name: '牛奶', category: '乳品', location: '冷藏'),
        MaterialItem(id: _uid(), name: '新奶C（含赤砂糖）', category: '乳品', templateNo: '085', location: '冷藏'),
        MaterialItem(id: _uid(), name: '淡奶油（开封）', category: '乳品', location: '冷藏'),
        MaterialItem(id: _uid(), name: '糖浆（开封）', category: '辅料', location: '常温'),
        MaterialItem(id: _uid(), name: '茶底', category: '茶饮', location: '冷藏'),
      ];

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

  MaterialItem? materialByTpl(String tpl) {
    final t = tpl.trim();
    if (t.isEmpty) return null;
    for (final m in materials) {
      if (m.templateNo.trim() == t) return m;
    }
    return null;
  }

  ExpiryRecord? findDup(String codeId) {
    if (codeId.isEmpty) return null;
    for (final r in records) {
      if (r.codeId == codeId && r.status != 'invalid') return r;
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

  /// 入库：模板号已绑定时直接带出物料；未绑定时自动创建并绑定
  ExpiryRecord addFromCode(
    ParsedCode p, {
    String? overrideName,
    String? pickedMaterialId,
    int qty = 1,
    String location = '',
    String operatorName = '',
    String note = '',
  }) {
    String matId = '';
    String name = (overrideName ?? '').trim();

    if (pickedMaterialId != null && pickedMaterialId.isNotEmpty) {
      final m = materialById(pickedMaterialId);
      if (m != null) {
        matId = m.id;
        name = m.name;
        if (m.templateNo.trim().isEmpty && p.templateNo.isNotEmpty) {
          m.templateNo = p.templateNo;
        }
      }
    } else if (name.isNotEmpty) {
      MaterialItem? exist;
      for (final m in materials) {
        if (m.name == name) {
          exist = m;
          break;
        }
      }
      if (exist != null) {
        matId = exist.id;
        if (exist.templateNo.trim().isEmpty && p.templateNo.isNotEmpty) {
          exist.templateNo = p.templateNo;
        }
      } else {
        final nm = MaterialItem(
          id: _uid(),
          name: name,
          templateNo: p.templateNo,
          location: location,
        );
        materials.add(nm);
        matId = nm.id;
      }
    }

    if (name.isEmpty) name = '（未命名物料）';

    final rec = ExpiryRecord(
      id: _uid(),
      raw: p.raw,
      codeId: p.codeId,
      type: p.type,
      expireAt: p.expireAt,
      qty: qty < 1 ? 1 : qty,
      templateNo: p.templateNo,
      materialId: matId,
      materialName: name,
      location: location,
      operator: operatorName,
      note: note,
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

  /// 连续扫码批量入库：一次落盘；未建档的模板不自动建物料，只留占位名
  Future<int> addScannedRecords(List<ParsedCode> codes,
      {String location = '', String operatorName = ''}) async {
    var n = 0;
    for (final p in codes) {
      if (!p.ok) continue;
      final m = materialByTpl(p.templateNo);
      records.add(ExpiryRecord(
        id: _uid(),
        raw: p.raw,
        codeId: p.codeId,
        type: p.type,
        expireAt: p.expireAt,
        qty: p.qty < 1 ? 1 : p.qty,
        templateNo: p.templateNo,
        materialId: m?.id ?? '',
        materialName: m?.name ?? '模板 #${p.templateNo}（未建档）',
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
    // 关键：这个模板号之前可能有「未建档」入账的记录，建档后一并认领
    final tpl = m.templateNo.trim();
    if (tpl.isNotEmpty) {
      for (final r in records) {
        if (r.materialId.isEmpty && r.templateNo.trim() == tpl) {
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

  /// 记录里出现过、但还没有物料绑定的模板号（去重、保序）
  List<String> unboundTplsInRecords() {
    final out = <String>[];
    for (final r in records) {
      final tpl = r.templateNo.trim();
      if (tpl.isEmpty) continue;
      if (materialByTpl(tpl) != null) continue;
      if (!out.contains(tpl)) out.add(tpl);
    }
    return out;
  }
}
