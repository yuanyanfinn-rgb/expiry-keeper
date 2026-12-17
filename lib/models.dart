/// 数据模型 + 二维码解析 + 效期分级
/// 与网页版保持同一套规则，保证两端口径一致。
library;

import 'dart:convert';

/// 物料档案：扫码时按「物料码」认物（标签二维码第 1 段，如 1704069127987780281）
/// 物料分类：门店固定两类 + 未分类（空串）。
/// 旧数据里自由填写的类别文字统一归到「未分类」。
const String kMaterialCatKitchen = '后厨物料';
const String kMaterialCatFront = '前台物料';
const String kMaterialCatNone = '';

/// 分类下拉/筛选的可选项（不含「全部」，未分类用 kMaterialCatNone）
const List<String> kMaterialCategories = [kMaterialCatKitchen, kMaterialCatFront];

/// 归整物料分类：只认「后厨物料」「前台物料」，其它（空/旧自定义文字）→ 未分类
String normalizeMaterialCategory(String? v) {
  final t = (v ?? '').trim();
  if (t == kMaterialCatKitchen || t == kMaterialCatFront) return t;
  return kMaterialCatNone;
}

/// 分类展示名：未分类（空串）→「未分类」
String materialCategoryLabel(String? v) {
  final c = normalizeMaterialCategory(v);
  return c.isEmpty ? '未分类' : c;
}

class MaterialItem {
  String id;
  String name;
  String category;

  /// 物料码：标签二维码**第 1 段**，同一物料固定不变 —— 认物的唯一主键。
  String materialCode;

  /// 模板号：标签二维码**第 5 段**（如 085）—— 只作信息展示，不参与认物。
  String templateNo;

  String location;

  MaterialItem({
    required this.id,
    required this.name,
    this.category = '',
    this.materialCode = '',
    this.templateNo = '',
    this.location = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'category': category,
        'materialCode': materialCode,
        'templateNo': templateNo,
        'location': location,
      };

  factory MaterialItem.fromJson(Map<String, dynamic> j) => MaterialItem(
        id: (j['id'] ?? '').toString(),
        name: safeName(j['name']),
        category: normalizeMaterialCategory((j['category'] ?? '').toString()),
        materialCode: (j['materialCode'] ?? '').toString(),
        templateNo: (j['templateNo'] ?? '').toString(),
        location: (j['location'] ?? '').toString(),
      );
}

/// 一条在库/已处理记录
class ExpiryRecord {
  String id;
  String raw;
  String codeId;
  String type;
  int expireAt; // 毫秒时间戳
  int qty;
  String templateNo;
  String materialId;
  String materialName;
  String location;
  String operator;
  String note;
  int scannedAt;
  String status; // active / done / invalid
  int doneAt;
  String doneBy;
  String doneAct;

  ExpiryRecord({
    required this.id,
    this.raw = '',
    this.codeId = '',
    this.type = '2',
    required this.expireAt,
    this.qty = 1,
    this.templateNo = '',
    this.materialId = '',
    required this.materialName,
    this.location = '',
    this.operator = '',
    this.note = '',
    required this.scannedAt,
    this.status = 'active',
    this.doneAt = 0,
    this.doneBy = '',
    this.doneAct = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'raw': raw,
        'codeId': codeId,
        'type': type,
        'expireAt': expireAt,
        'qty': qty,
        'templateNo': templateNo,
        'materialId': materialId,
        'materialName': materialName,
        'location': location,
        'operator': operator,
        'note': note,
        'scannedAt': scannedAt,
        'status': status,
        'doneAt': doneAt,
        'doneBy': doneBy,
        'doneAct': doneAct,
      };

  factory ExpiryRecord.fromJson(Map<String, dynamic> j) => ExpiryRecord(
        id: (j['id'] ?? '').toString(),
        raw: (j['raw'] ?? '').toString(),
        codeId: (j['codeId'] ?? '').toString(),
        type: (j['type'] ?? '2').toString(),
        expireAt: validTs(j['expireAt']) ? j['expireAt'] as int : 0,
        qty: numOr(j['qty'], 1),
        templateNo: (j['templateNo'] ?? '').toString(),
        materialId: (j['materialId'] ?? '').toString(),
        materialName: safeName(j['materialName']),
        location: (j['location'] ?? '').toString(),
        operator: (j['operator'] ?? '').toString(),
        note: (j['note'] ?? '').toString(),
        scannedAt: validTs(j['scannedAt']) ? j['scannedAt'] as int : 0,
        status: (j['status'] ?? 'active').toString(),
        doneAt: validTs(j['doneAt']) ? j['doneAt'] as int : 0,
        doneBy: (j['doneBy'] ?? '').toString(),
        doneAct: (j['doneAct'] ?? '').toString(),
      );
}

/// 扫码解析结果
class ParsedCode {
  final bool ok;
  final String raw;

  /// 第 1 段：**物料码**（认物依据）
  final String codeId;
  final String type;
  final int expireAt;
  final int qty;

  /// 第 5 段：模板号（仅信息展示）
  final String templateNo;

  ParsedCode({
    required this.ok,
    required this.raw,
    this.codeId = '',
    this.type = '2',
    this.expireAt = 0,
    this.qty = 1,
    this.templateNo = '',
  });
}

bool validTs(dynamic v) => v is int && v > 0;
int numOr(dynamic v, int d) {
  final n = int.tryParse(v?.toString() ?? '');
  return (n != null && n > 0) ? n : d;
}

String safeName(dynamic v) {
  final s = (v ?? '').toString().trim();
  if (s.isEmpty || s == 'undefined' || s == 'null' || s == 'NaN') return '（未命名物料）';
  return s;
}

/// 标签格式：物料码 * 类型 * yy-MM-dd HH:mm * 份数 * 模板号
final RegExp _codeRe = RegExp(
  r'^\s*(\d{6,26})\s*\*\s*(\d{1,3})\s*\*\s*(\d{2,4}-\d{1,2}-\d{1,2}[ T]\d{1,2}:\d{2})\s*\*\s*(\d{1,4})\s*\*\s*(\d{1,6})\s*$',
);

/// 严格解析时间：按同样的口径做回读校验，避免 13 月 45 日被静默滚动成合法日期
int? parseStamp(String s) {
  final m = RegExp(r'^(\d{2,4})-(\d{1,2})-(\d{1,2})[ T](\d{1,2}):(\d{2})$').firstMatch(s.trim());
  if (m == null) return null;
  var y = int.parse(m.group(1)!);
  final mo = int.parse(m.group(2)!);
  final da = int.parse(m.group(3)!);
  final hh = int.parse(m.group(4)!);
  final mi = int.parse(m.group(5)!);
  if (y < 100) y += 2000;
  if (mo < 1 || mo > 12 || da < 1 || da > 31 || hh > 23 || mi > 59) return null;
  final d = DateTime(y, mo, da, hh, mi);
  if (d.year != y || d.month != mo || d.day != da || d.hour != hh || d.minute != mi) return null;
  return d.millisecondsSinceEpoch;
}

ParsedCode parseCode(String raw) {
  final text = raw.trim();
  final m = _codeRe.firstMatch(text);
  if (m == null) return ParsedCode(ok: false, raw: text);
  final ts = parseStamp(m.group(3)!);
  if (ts == null) return ParsedCode(ok: false, raw: text);
  return ParsedCode(
    ok: true,
    raw: text,
    codeId: m.group(1)!,
    type: m.group(2)!,
    expireAt: ts,
    qty: int.tryParse(m.group(4)!) ?? 1,
    templateNo: m.group(5)!,
  );
}

/// 倒计时文案
String fmtRest(int ms) {
  final a = ms.abs();
  const day = 86400000, hour = 3600000, min = 60000;
  final dd = a ~/ day;
  final hh = (a % day) ~/ hour;
  final mm = (a % hour) ~/ min;
  String s;
  if (dd > 0) {
    s = '$dd 天${hh > 0 ? ' $hh 小时' : ''}';
  } else if (hh > 0) {
    s = '$hh 小时${mm > 0 ? ' $mm 分' : ''}';
  } else {
    s = '${mm == 0 ? 1 : mm} 分钟';
  }
  return ms >= 0 ? '剩 $s' : '已过期 $s';
}

String two(int n) => n < 10 ? '0$n' : '$n';

String fmtDT(int ts) {
  if (!validTs(ts)) return '时间缺失';
  final d = DateTime.fromMillisecondsSinceEpoch(ts);
  final n = DateTime.now();
  final t = '${two(d.hour)}:${two(d.minute)}';
  final sameDay = d.year == n.year && d.month == n.month && d.day == n.day;
  if (sameDay) return '今天 $t';
  final tomorrow = n.add(const Duration(days: 1));
  if (d.year == tomorrow.year && d.month == tomorrow.month && d.day == tomorrow.day) return '明天 $t';
  final yest = n.subtract(const Duration(days: 1));
  if (d.year == yest.year && d.month == yest.month && d.day == yest.day) return '昨天 $t';
  return '${d.month}月${d.day}日 $t';
}

String fmtShort(int ts) {
  if (!validTs(ts)) return '--';
  final d = DateTime.fromMillisecondsSinceEpoch(ts);
  return '${d.month}/${d.day} ${two(d.hour)}:${two(d.minute)}';
}

enum Bucket { expired, urgent, soon, ok }

Bucket bucketOf(int expireAt, {int warn1 = 24, int warn2 = 72}) {
  final now = DateTime.now().millisecondsSinceEpoch;
  if (expireAt <= now) return Bucket.expired;
  if (expireAt <= now + warn1 * 3600000) return Bucket.urgent;
  if (expireAt <= now + warn2 * 3600000) return Bucket.soon;
  return Bucket.ok;
}

String bucketLabel(Bucket b) {
  switch (b) {
    case Bucket.expired:
      return '已过期';
    case Bucket.urgent:
      return '24 小时内';
    case Bucket.soon:
      return '3 天内';
    case Bucket.ok:
      return '正常';
  }
}

/// 导出内容（按门店要求）：只保留 物料名称 / 效期 / 状态 三列，每行一条，字段用 `/` 分隔。
/// 效期用完整时间 `yyyy-MM-dd HH:mm`（不用「今天/明天」这种相对说法，导出到别处也不歧义）。
/// 记录状态文案（导出、历史页共用）：
/// 打烊清理 / 已处理 / 异常 / 已过期 / 24 小时内 / 3 天内 / 正常
String recordStatusLabel(ExpiryRecord r) {
  switch (r.status) {
    case 'cleared':
      return '打烊清理';
    case 'done':
      return '已处理';
    case 'invalid':
      return '异常';
  }
  return bucketLabel(bucketOf(r.expireAt));
}

String recordsToCsv(List<ExpiryRecord> list) {
  final buf = StringBuffer();
  for (final r in list) {
    buf.writeln('${r.materialName}/${_fullDT(r.expireAt)}/${recordStatusLabel(r)}');
  }
  return buf.toString();
}

/// 「隔天到期物料导出」筛选：到期时间落在 (fromHours, hours] 小时窗口内的**在库**记录。
/// 导出「3 天内」那一档：fromHours = warn1（24 小时内那档不导）、hours = warn2（3 天）。
/// 不含已过期、已处理、打烊清理。
List<ExpiryRecord> filterExpiringWithin(List<ExpiryRecord> all,
    {required int hours, int fromHours = 0, int? now}) {
  final t = now ?? DateTime.now().millisecondsSinceEpoch;
  return all.where((r) {
    if (r.status != 'active') return false;
    final rest = r.expireAt - t;
    return rest > fromHours * 3600000 && rest <= hours * 3600000;
  }).toList();
}

String _fullDT(int ts) {
  if (!validTs(ts)) return '时间缺失';
  final d = DateTime.fromMillisecondsSinceEpoch(ts);
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

String encodeState(List<MaterialItem> mats, List<ExpiryRecord> recs, Map<String, dynamic> settings) {
  return jsonEncode({
    'materials': mats.map((e) => e.toJson()).toList(),
    'records': recs.map((e) => e.toJson()).toList(),
    'settings': settings,
  });
}
