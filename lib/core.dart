/// 凑票夹核心逻辑：纯 Dart，无 AI、无网络。单元测试见 test/core_test.dart。
library;

enum InvoiceStatus { unused, selected, reimbursed }

class Invoice {
  final String id;
  final String number; // 发票号码
  final String code; // 发票代码（旧版）
  final String date; // 开票日期 yyyy-MM-dd
  final String seller; // 销售方
  final String buyer; // 购买方
  final int amountCents; // 价税合计（分）
  final int taxCents; // 税额（分）
  final String category; // 差旅/餐饮/办公/交通/住宿/其他
  final String source; // 导入来源：PDF/粘贴/手动/示例/CSV
  final String fileName;
  final InvoiceStatus status;
  final String note;

  const Invoice({
    required this.id,
    this.number = '',
    this.code = '',
    this.date = '',
    this.seller = '',
    this.buyer = '',
    required this.amountCents,
    this.taxCents = 0,
    this.category = '其他',
    this.source = '手动',
    this.fileName = '',
    this.status = InvoiceStatus.unused,
    this.note = '',
  });

  Invoice copyWith({InvoiceStatus? status, String? category, String? note}) {
    return Invoice(
      id: id, number: number, code: code, date: date, seller: seller,
      buyer: buyer, amountCents: amountCents, taxCents: taxCents,
      category: category ?? this.category, source: source,
      fileName: fileName, status: status ?? this.status, note: note ?? this.note,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id, 'number': number, 'code': code, 'date': date,
        'seller': seller, 'buyer': buyer, 'amountCents': amountCents,
        'taxCents': taxCents, 'category': category, 'source': source,
        'fileName': fileName, 'status': status.name, 'note': note,
      };

  factory Invoice.fromJson(Map<String, dynamic> j) => Invoice(
        id: j['id'] as String,
        number: (j['number'] ?? '') as String,
        code: (j['code'] ?? '') as String,
        date: (j['date'] ?? '') as String,
        seller: (j['seller'] ?? '') as String,
        buyer: (j['buyer'] ?? '') as String,
        amountCents: (j['amountCents'] ?? 0) as int,
        taxCents: (j['taxCents'] ?? 0) as int,
        category: (j['category'] ?? '其他') as String,
        source: (j['source'] ?? '手动') as String,
        fileName: (j['fileName'] ?? '') as String,
        status: InvoiceStatus.values.firstWhere(
          (s) => s.name == j['status'],
          orElse: () => InvoiceStatus.unused,
        ),
        note: (j['note'] ?? '') as String,
      );
}

String fmtYuan(int cents) {
  final v = cents / 100;
  return '¥${v.toStringAsFixed(2)}';
}

int parseYuanToCents(String s) {
  final m = RegExp(r'-?[\d,]+(?:\.\d+)?').firstMatch(s.replaceAll('，', ','));
  if (m == null) return 0;
  final v = double.tryParse(m.group(0)!.replaceAll(',', '')) ?? 0;
  return (v * 100).round();
}

/// 从电子发票 PDF 文本层 / 粘贴文本中用规则提取字段。识别不了的字段留空，
/// 由用户在确认表单里补——不猜、不编。
class ParsedInvoice {
  String number = '';
  String code = '';
  String date = '';
  String seller = '';
  String buyer = '';
  int amountCents = 0;
  int taxCents = 0;
  List<String> missing = [];
}

ParsedInvoice parseInvoiceText(String raw) {
  final text = raw.replaceAll('：', ':').replaceAll('　', ' ');
  final p = ParsedInvoice();

  String? grab(List<RegExp> patterns) {
    for (final re in patterns) {
      final m = re.firstMatch(text);
      if (m != null && m.group(1)!.trim().isNotEmpty) return m.group(1)!.trim();
    }
    return null;
  }

  p.number = grab([
        RegExp(r'发票号码\s*:?\s*(\d{8,20})'),
        RegExp(r'发票号\s*:?\s*(\d{8,20})'),
      ]) ??
      '';
  p.code = grab([RegExp(r'发票代码\s*:?\s*(\d{10,12})')]) ?? '';

  final dateStr = grab([
    RegExp(r'开票日期\s*:?\s*(\d{4})\s*年\s*(\d{1,2})\s*月\s*(\d{1,2})\s*日'),
    RegExp(r'开票日期\s*:?\s*(\d{4})[-/](\d{1,2})[-/](\d{1,2})'),
  ]);
  final compact = RegExp(r'开票日期\s*:?\s*(\d{4})(\d{2})(\d{2})').firstMatch(text);
  if (compact != null) {
    p.date = '${compact.group(1)}-${compact.group(2)}-${compact.group(3)}';
  } else if (dateStr != null) {
    final m = RegExp(r'(\d{4})\D+(\d{1,2})\D+(\d{1,2})').firstMatch(
        RegExp(r'开票日期\s*:?\s*([0-9年月日\-/ ]+)').firstMatch(text)?.group(1) ?? '');
    if (m != null) {
      p.date =
          '${m.group(1)}-${m.group(2)!.padLeft(2, '0')}-${m.group(3)!.padLeft(2, '0')}';
    }
  }

  // 价税合计优先，其次「合计」「总金额」附近的最大金额
  final totalStr = grab([
    RegExp(r'价税合计[^0-9¥￥]{0,20}[¥￥]?\s*([\d,]+\.\d{2})'),
    RegExp(r'合计金额\s*:?\s*[¥￥]?\s*([\d,]+\.\d{2})'),
    RegExp(r'总金额\s*:?\s*[¥￥]?\s*([\d,]+\.\d{2})'),
  ]);
  if (totalStr != null) p.amountCents = parseYuanToCents(totalStr);

  final taxStr = grab([
    RegExp(r'税额\s*:?\s*[¥￥]?\s*([\d,]+\.\d{2})'),
  ]);
  if (taxStr != null) p.taxCents = parseYuanToCents(taxStr);

  p.seller = grab([
        RegExp(r'销售方名称\s*:?\s*([^\n\r]{2,40})'),
        RegExp(r'销\s*售\s*方\s*:?\s*([^\n\r]{2,40})'),
      ]) ??
      '';
  p.buyer = grab([
        RegExp(r'购买方名称\s*:?\s*([^\n\r]{2,40})'),
        RegExp(r'购\s*买\s*方\s*:?\s*([^\n\r]{2,40})'),
      ]) ??
      '';

  if (p.number.isEmpty) p.missing.add('发票号码');
  if (p.date.isEmpty) p.missing.add('开票日期');
  if (p.amountCents == 0) p.missing.add('价税合计');
  if (p.seller.isEmpty) p.missing.add('销售方');
  return p;
}

/// 重复发票检测：同发票号码（非空）视为重复，返回重复组。
List<List<Invoice>> findDuplicates(List<Invoice> invoices) {
  final byNumber = <String, List<Invoice>>{};
  for (final inv in invoices) {
    if (inv.number.isEmpty) continue;
    byNumber.putIfAbsent(inv.number, () => []).add(inv);
  }
  return byNumber.values.where((g) => g.length > 1).toList();
}

class PackResult {
  final List<Invoice> picked;
  final int totalCents;
  final int targetCents;
  const PackResult(this.picked, this.totalCents, this.targetCents);
  int get diffCents => totalCents - targetCents;
  bool get exact => diffCents == 0;
}

/// 凑票：子集和动态规划（金额以分为单位）。
/// mode: exactOrUnder 只取不超过目标的最接近组合；
///       closest 取差额绝对值最小（可略超）。
/// 目标过大时按上限截断 DP 规模，发票数多时仍可运行。
PackResult packInvoices(
  List<Invoice> pool,
  int targetCents, {
  bool allowOver = false,
}) {
  final items = pool.where((i) => i.amountCents > 0).toList();
  if (items.isEmpty || targetCents <= 0) {
    return PackResult(const [], 0, targetCents);
  }
  final maxItem = items.map((i) => i.amountCents).reduce((a, b) => a > b ? a : b);
  // DP 上限：不超过目标时到 target；允许超出时到 target + 最大单张。
  var cap = allowOver ? targetCents + maxItem : targetCents;
  const hardCap = 20000000; // 20 万元（分），防内存爆炸
  if (cap > hardCap) cap = hardCap;

  // dp[sum] = 达到该金额所用的最后一张发票下标，prev[sum] = 前一金额
  final dp = List<int>.filled(cap + 1, -2);
  final prev = List<int>.filled(cap + 1, -1);
  dp[0] = -1;
  for (var idx = 0; idx < items.length; idx++) {
    final w = items[idx].amountCents;
    for (var s = cap - w; s >= 0; s--) {
      if (dp[s] != -2 && dp[s + w] == -2) {
        dp[s + w] = idx;
        prev[s + w] = s;
      }
    }
    if (dp[targetCents] != -2 && !allowOver) break;
  }

  int best = 0;
  if (allowOver) {
    var bestDiff = 1 << 62;
    for (var s = 0; s <= cap; s++) {
      if (dp[s] == -2) continue;
      final diff = (s - targetCents).abs();
      if (diff < bestDiff || (diff == bestDiff && s <= targetCents && best > targetCents)) {
        bestDiff = diff;
        best = s;
      }
    }
  } else {
    for (var s = cap; s >= 0; s--) {
      if (dp[s] != -2) {
        best = s;
        break;
      }
    }
  }

  final picked = <Invoice>[];
  var cur = best;
  while (cur > 0 && dp[cur] >= 0) {
    picked.add(items[dp[cur]]);
    cur = prev[cur];
  }
  return PackResult(picked.reversed.toList(), best, targetCents);
}

String invoicesToCsv(List<Invoice> invoices) {
  String esc(String v) =>
      v.contains(',') || v.contains('"') || v.contains('\n')
          ? '"${v.replaceAll('"', '""')}"'
          : v;
  final rows = <String>[
    '发票号码,发票代码,开票日期,销售方,购买方,价税合计(元),税额(元),类别,状态,来源,文件名,备注',
    for (final i in invoices)
      [
        i.number, i.code, i.date, i.seller, i.buyer,
        (i.amountCents / 100).toStringAsFixed(2),
        (i.taxCents / 100).toStringAsFixed(2),
        i.category,
        switch (i.status) {
          InvoiceStatus.unused => '未报销',
          InvoiceStatus.selected => '已选入报销包',
          InvoiceStatus.reimbursed => '已报销',
        },
        i.source, i.fileName, i.note,
      ].map(esc).join(','),
  ];
  return rows.join('\r\n');
}

/// 虚构示例发票（明确标注），让用户打开就能试凑票。
List<Invoice> sampleInvoices() {
  Invoice s(String id, String num, String date, String seller, double yuan,
          String cat) =>
      Invoice(
        id: id, number: num, date: date, seller: seller,
        buyer: '示例科技有限公司', amountCents: (yuan * 100).round(),
        category: cat, source: '示例', note: '虚构示例',
      );
  return [
    s('s1', '2611200000001001', '2026-12-02', '示例航空票务', 860.00, '差旅'),
    s('s2', '2611200000001002', '2026-12-03', '示例酒店', 520.00, '住宿'),
    s('s3', '2611200000001003', '2026-12-03', '示例餐饮', 186.50, '餐饮'),
    s('s4', '2611200000001004', '2026-12-05', '示例打车平台', 73.20, '交通'),
    s('s5', '2611200000001005', '2026-12-06', '示例办公用品', 240.00, '办公'),
    s('s6', '2611200000001006', '2026-12-08', '示例餐饮', 120.00, '餐饮'),
    s('s7', '2611200000001007', '2026-12-09', '示例酒店', 380.00, '住宿'),
    s('s8', '2611200000001008', '2026-12-10', '示例打车平台', 45.80, '交通'),
    s('s9', '2611200000001009', '2026-12-11', '示例快递', 28.00, '办公'),
    s('s10', '2611200000001010', '2026-12-12', '示例餐饮', 96.00, '餐饮'),
  ];
}

/// 按销售方/文本关键词猜类别（OCR 与截图导入用），猜不中归其他。
String guessCategory(String text) {
  const rules = <String, List<String>>{
    '住宿': ['酒店', '宾馆', '民宿', '旅馆', '客栈', '住宿'],
    '餐饮': ['餐饮', '餐厅', '饭店', '火锅', '咖啡', '奶茶', '食品', '小吃', '食堂'],
    '交通': ['打车', '出租', '滴滴', '高铁', '铁路', '航空', '机票', '客运', '地铁', '公交', '加油', '停车', '过路'],
    '差旅': ['旅行', '旅游', '票务', '行程单'],
    '办公': ['办公', '文具', '打印', '快递', '物流', '电脑', '软件', '通讯', '电信', '移动', '联通'],
  };
  for (final entry in rules.entries) {
    if (entry.value.any(text.contains)) return entry.key;
  }
  return '其他';
}

class Stats {
  final int totalCents;
  final int count;
  final Map<String, int> byCategory;
  final Map<String, int> byMonth;
  final Map<InvoiceStatus, int> byStatusCents;
  final Map<InvoiceStatus, int> byStatusCount;
  final int duplicateCount;
  const Stats(this.totalCents, this.count, this.byCategory, this.byMonth,
      this.byStatusCents, this.byStatusCount, this.duplicateCount);
}

Stats computeStats(List<Invoice> invoices) {
  final byCategory = <String, int>{};
  final byMonth = <String, int>{};
  final byStatusCents = <InvoiceStatus, int>{};
  final byStatusCount = <InvoiceStatus, int>{};
  var total = 0;
  for (final i in invoices) {
    total += i.amountCents;
    byCategory[i.category] = (byCategory[i.category] ?? 0) + i.amountCents;
    final month = i.date.length >= 7 ? i.date.substring(0, 7) : '未知日期';
    byMonth[month] = (byMonth[month] ?? 0) + i.amountCents;
    byStatusCents[i.status] = (byStatusCents[i.status] ?? 0) + i.amountCents;
    byStatusCount[i.status] = (byStatusCount[i.status] ?? 0) + 1;
  }
  return Stats(total, invoices.length, byCategory, byMonth, byStatusCents,
      byStatusCount, findDuplicates(invoices).length);
}

/// 图片上传校验：格式（按文件头魔数，不信扩展名）与大小。
/// 返回 null 表示通过，否则返回给用户看的拒绝原因。
const int maxImageBytes = 20 * 1024 * 1024; // 20MB

String? validateImageBytes(List<int> bytes) {
  if (bytes.isEmpty) return '文件是空的';
  if (bytes.length > maxImageBytes) {
    return '图片 ${(bytes.length / 1024 / 1024).toStringAsFixed(1)}MB，超过 20MB 上限，请压缩后重试';
  }
  bool startsWith(List<int> sig, [int offset = 0]) {
    if (bytes.length < offset + sig.length) return false;
    for (var i = 0; i < sig.length; i++) {
      if (bytes[offset + i] != sig[i]) return false;
    }
    return true;
  }

  final isJpeg = startsWith([0xFF, 0xD8, 0xFF]);
  final isPng = startsWith([0x89, 0x50, 0x4E, 0x47]);
  final isWebp = startsWith([0x52, 0x49, 0x46, 0x46]) &&
      startsWith([0x57, 0x45, 0x42, 0x50], 8);
  if (isJpeg || isPng || isWebp) return null;
  if (startsWith([0x47, 0x49, 0x46])) return 'GIF 不支持，请转成 JPG/PNG 截图';
  if (startsWith([0x42, 0x4D])) return 'BMP 不支持，请转成 JPG/PNG';
  if (bytes.length > 12 &&
      String.fromCharCodes(bytes.sublist(4, 8)) == 'ftyp') {
    return 'HEIC/HEIF 不支持，请在相册里转成 JPG 后再选';
  }
  return '不是可识别的图片文件（仅支持 JPG/PNG/WebP）';
}
