/// 凑票夹核心逻辑：纯 Dart，无 AI、无网络。单元测试见 test/core_test.dart 与 test/stress_test.dart。
library;

enum InvoiceStatus { unused, selected, reimbursed }

int _idCounter = 0;

/// 单调递增 + 微秒时间戳 ID 生成器，避免批量导入 CSV/PDF 时在 Web 毫秒精度下碰撞。
String generateInvoiceId() {
  _idCounter++;
  final ts = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final seq = _idCounter.toRadixString(36);
  return '${ts}_$seq';
}

class Invoice {
  final String id;
  final String number; // 发票号码
  final String code; // 发票代码（旧版）
  final String date; // 开票日期 yyyy-MM-dd
  final String seller; // 销售方
  final String buyer; // 购买方
  final int amountCents; // 价税合计（分），红字冲红发票为负值
  final int taxCents; // 税额（分）
  final String category; // 差旅/餐饮/办公/交通/住宿/其他
  final String source; // 导入来源：PDF/粘贴/手动/示例/CSV/OCR拍照/截图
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
      id: id,
      number: number,
      code: code,
      date: date,
      seller: seller,
      buyer: buyer,
      amountCents: amountCents,
      taxCents: taxCents,
      category: category ?? this.category,
      source: source,
      fileName: fileName,
      status: status ?? this.status,
      note: note ?? this.note,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'number': number,
        'code': code,
        'date': date,
        'seller': seller,
        'buyer': buyer,
        'amountCents': amountCents,
        'taxCents': taxCents,
        'category': category,
        'source': source,
        'fileName': fileName,
        'status': status.name,
        'note': note,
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
  final sign = cents < 0 ? '-' : '';
  final v = cents.abs() / 100;
  return '$sign¥${v.toStringAsFixed(2)}';
}

int parseYuanToCents(String s) {
  final normalized = s.replaceAll('，', ',').replaceAll('－', '-');
  final m = RegExp(r'-?\s*[\d,]+(?:\.\d+)?').firstMatch(normalized);
  if (m == null) return 0;
  final rawNum = m.group(0)!.replaceAll(',', '').replaceAll(RegExp(r'\s+'), '');
  final v = double.tryParse(rawNum) ?? 0;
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
  bool isRedLetter = false;
  List<String> missing = [];
}

String _cleanPartyName(String raw) {
  var v = raw.trim();
  // 双栏 PDF 同行提取时，截断右侧紧邻的下一个标签
  final cut = RegExp(
    r'\s+(?:销\s*售\s*方|购\s*买\s*方|名\s*称\s*:|统一社会信用代码|纳税人识别号|税\s*号|发票号码|发票代码|开票日期)',
  ).firstMatch(v);
  if (cut != null) {
    v = v.substring(0, cut.start).trim();
  }
  if (v == '信息' || v == '名称' || v == '基本信息' || v.length < 2) {
    return '';
  }
  return v;
}

int _signedCentsFromMatch(RegExpMatch m) {
  final prefix = m.group(1) ?? '';
  final numPart = m.group(2) ?? '';
  final cents = parseYuanToCents(numPart).abs();
  final isNeg = prefix.contains('-') || numPart.trimLeft().startsWith('-');
  return isNeg ? -cents : cents;
}

ParsedInvoice parseInvoiceText(String raw) {
  final text = raw
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll('：', ':')
      .replaceAll('　', ' ')
      .replaceAll('－', '-');
  final p = ParsedInvoice();
  p.isRedLetter = text.contains('红字');

  String? grab(List<RegExp> patterns) {
    for (final re in patterns) {
      final m = re.firstMatch(text);
      if (m != null && (m.group(1)?.trim().isNotEmpty ?? false)) {
        return m.group(1)!.trim();
      }
    }
    return null;
  }

  p.number = grab([
        RegExp(r'发票号码\s*:?\s*(\d{8,20})'),
        RegExp(r'发票号\s*:?\s*(\d{8,20})'),
      ]) ??
      '';
  p.code = grab([RegExp(r'发票代码\s*:?\s*(\d{10,12})')]) ?? '';

  // 直接从命中的正则捕获组提取年月日，避免文本前部出现"开票日期"说明文字时二次匹配错位
  final datePatterns = [
    RegExp(r'开票日期\s*:?\s*(\d{4})\s*年\s*(\d{1,2})\s*月\s*(\d{1,2})\s*日'),
    RegExp(r'开票日期\s*:?\s*(\d{4})[-/](\d{1,2})[-/](\d{1,2})'),
    RegExp(r'开票日期\s*:?\s*(\d{4})(\d{2})(\d{2})(?!\d)'),
  ];
  for (final re in datePatterns) {
    final m = re.firstMatch(text);
    if (m != null) {
      final year = int.tryParse(m.group(1)!) ?? 0;
      final month = int.tryParse(m.group(2)!) ?? 0;
      final day = int.tryParse(m.group(3)!) ?? 0;
      if (year >= 1990 && year <= 2100 && month >= 1 && month <= 12 && day >= 1 && day <= 31) {
        p.date =
            '${m.group(1)}-${m.group(2)!.padLeft(2, '0')}-${m.group(3)!.padLeft(2, '0')}';
        break;
      }
    }
  }

  // 价税合计（兼容超 20 字符中文大写、跨行、红字负数、铁路电子客票"票价"）
  final totalPatterns = [
    RegExp(
      r'价税合计[\s\S]{0,80}?[（(]\s*小写\s*[)）]\s*(-\s*[¥￥]|[¥￥]\s*-|[¥￥]?)\s*(-?[\d,]+\.\d{2})',
    ),
    RegExp(
      r'价税合计[^0-9¥￥\-]{0,60}(-\s*[¥￥]|[¥￥]\s*-|[¥￥]?)\s*(-?[\d,]+\.\d{2})',
    ),
    RegExp(
      r'合计金额\s*:?\s*(-\s*[¥￥]|[¥￥]\s*-|[¥￥]?)\s*(-?[\d,]+\.\d{2})',
    ),
    RegExp(
      r'总金额\s*:?\s*(-\s*[¥￥]|[¥￥]\s*-|[¥￥]?)\s*(-?[\d,]+\.\d{2})',
    ),
    RegExp(
      r'票\s*价\s*:?\s*(-\s*[¥￥]|[¥￥]\s*-|[¥￥]?)\s*(-?[\d,]+\.\d{2})',
    ),
  ];
  for (final re in totalPatterns) {
    final m = re.firstMatch(text);
    if (m != null) {
      p.amountCents = _signedCentsFromMatch(m);
      if (p.amountCents < 0) p.isRedLetter = true;
      break;
    }
  }

  // 税额：取全文最后一个显式"税额"数值（兼容各种 PDF 字体对 ¥/￥/RMB/符号编码），
  // 无则尝试匹配"合计 金额 税额"汇总行（支持跨行提取）
  final taxMatches = RegExp(
    r'税\s*额\s*:?\s*(-?\s*[¥￥\\¤\uFFFD]?|[¥￥\\¤\uFFFD]\s*-|[^\d\n\r\-]{0,3})\s*(-?[\d,]+\.\d{2})',
  ).allMatches(text).toList();
  if (taxMatches.isNotEmpty) {
    p.taxCents = _signedCentsFromMatch(taxMatches.last);
  } else {
    final sumRow = RegExp(
      r'合\s*计[\s\S]{0,16}?[¥￥\\¤\uFFFD]?\s*-?[\d,]+\.\d{2}[\s\n\r]+(-?\s*[¥￥\\¤\uFFFD]?|[¥￥\\¤\uFFFD]\s*-)\s*(-?[\d,]+\.\d{2})',
    ).firstMatch(text);
    if (sumRow != null) {
      p.taxCents = _signedCentsFromMatch(sumRow);
    }
  }

  // 销售方：兼容"销售方名称:"、国税双栏"销售方信息\n名称:"、"销售方:"及铁路电子客票
  String extractParty(List<RegExp> patterns) {
    for (final re in patterns) {
      final m = re.firstMatch(text);
      if (m != null) {
        final cleaned = _cleanPartyName(m.group(1) ?? '');
        if (cleaned.isNotEmpty) return cleaned;
      }
    }
    return '';
  }

  p.seller = extractParty([
    RegExp(r'销售方名称\s*:?\s*([^\n\r]{2,80})'),
    RegExp(r'销售方信息[\s\S]{0,40}?名\s*称\s*:\s*([^\n\r]{2,80})'),
    RegExp(r'销\s*售\s*方\s*:\s*([^\n\r]{2,80})'),
  ]);
  p.buyer = extractParty([
    RegExp(r'购买方名称\s*:?\s*([^\n\r]{2,80})'),
    RegExp(r'购买方信息[\s\S]{0,40}?名\s*称\s*:\s*([^\n\r]{2,80})'),
    RegExp(r'购\s*买\s*方\s*:\s*([^\n\r]{2,80})'),
  ]);

  // 兼容双栏 PDF 横向并排输出："购买方信息 销售方信息\n名称：A 名称：B"
  if (p.buyer.isEmpty || p.seller.isEmpty) {
    final nameMatches = RegExp(r'名\s*称\s*:\s*([^\n\r]{2,80})')
        .allMatches(text)
        .map((m) => _cleanPartyName(m.group(1) ?? ''))
        .where((s) => s.isNotEmpty)
        .toList();
    if (nameMatches.length >= 2) {
      if (p.buyer.isEmpty) p.buyer = nameMatches[0];
      if (p.seller.isEmpty) p.seller = nameMatches[1];
    }
  }

  // 铁路电子客票销售方兜底
  if (p.seller.isEmpty &&
      (text.contains('中国国家铁路集团有限公司') || text.contains('铁路电子客票'))) {
    p.seller = '中国国家铁路集团有限公司';
  }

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

int _gcd(int a, int b) {
  var x = a.abs();
  var y = b.abs();
  while (y != 0) {
    final t = x % y;
    x = y;
    y = t;
  }
  return x == 0 ? 1 : x;
}

/// 凑票：子集和动态规划（金额以分为单位），兼容 Native 64-bit 与 Web 32-bit JS。
/// - 默认过滤金额 <= 0（红字冲红/待补）发票
/// - 默认按非空发票号码去重，防止重复票被同时选入同一报销包
/// - 先按最大公约数 GCD 缩放状态空间，超出安全内存上限时自动降级为确定性贪心+局部替换，永不越界崩溃
PackResult packInvoices(
  List<Invoice> pool,
  int targetCents, {
  bool allowOver = false,
  bool deduplicateByNumber = true,
}) {
  if (targetCents <= 0) {
    return PackResult(const [], 0, targetCents);
  }

  final seenNumbers = <String>{};
  final items = <Invoice>[];
  for (final inv in pool) {
    if (inv.amountCents <= 0) continue;
    if (deduplicateByNumber && inv.number.isNotEmpty) {
      if (!seenNumbers.add(inv.number)) continue;
    }
    // 金额均为正。超过目标两倍的票即使单独使用也不如空集，
    // 不应让它减小 GCD 或把小目标推入贪心降级路径。
    if (inv.amountCents > targetCents &&
        (!allowOver || inv.amountCents - targetCents >= targetCents)) {
      continue;
    }
    items.add(inv);
  }
  if (items.isEmpty) {
    return PackResult(const [], 0, targetCents);
  }

  // GCD 缩放：例如整元发票直接缩小 100 倍状态空间
  var scale = targetCents;
  for (final item in items) {
    scale = _gcd(scale, item.amountCents);
    if (scale == 1) break;
  }

  final scaledTarget = targetCents ~/ scale;
  final weights = [for (final i in items) i.amountCents ~/ scale];
  final maxWeight = weights.reduce((a, b) => a > b ? a : b);
  final cap = allowOver ? scaledTarget + maxWeight : scaledTarget;

  // 安全上限 200 万状态（~16 MB），兼容移动端与 Web 浏览器不 OOM
  const hardCap = 2000000;
  if (cap > hardCap) {
    return _packGreedyFallback(items, targetCents, allowOver: allowOver);
  }

  // dp[sum] = 达到该金额所用的最后一张发票下标，prev[sum] = 前一金额
  final dp = List<int>.filled(cap + 1, -2);
  final prev = List<int>.filled(cap + 1, -1);
  dp[0] = -1;
  for (var idx = 0; idx < items.length; idx++) {
    final w = weights[idx];
    if (w > cap) continue;
    for (var s = cap - w; s >= 0; s--) {
      if (dp[s] != -2 && dp[s + w] == -2) {
        dp[s + w] = idx;
        prev[s + w] = s;
      }
    }
    if (dp[scaledTarget] != -2) break;
  }

  var best = 0;
  if (allowOver) {
    int? bestDiff;
    for (var s = 0; s <= cap; s++) {
      if (dp[s] == -2) continue;
      final diff = (s - scaledTarget).abs();
      if (bestDiff == null ||
          diff < bestDiff ||
          (diff == bestDiff && s <= scaledTarget && best > scaledTarget)) {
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
  final ordered = picked.reversed.toList();
  final total = ordered.fold(0, (sum, i) => sum + i.amountCents);
  return PackResult(ordered, total, targetCents);
}

PackResult _packGreedyFallback(
  List<Invoice> items,
  int targetCents, {
  required bool allowOver,
}) {
  final sorted = [...items]
    ..sort((a, b) => b.amountCents.compareTo(a.amountCents));
  final picked = <Invoice>[];
  var total = 0;
  for (final inv in sorted) {
    if (total + inv.amountCents <= targetCents) {
      picked.add(inv);
      total += inv.amountCents;
    }
  }
  if (allowOver && total < targetCents) {
    final pickedIds = picked.map((e) => e.id).toSet();
    Invoice? bestExtra;
    var bestDiff = (targetCents - total).abs();
    for (final inv in sorted) {
      if (pickedIds.contains(inv.id)) continue;
      final diff = (total + inv.amountCents - targetCents).abs();
      if (diff < bestDiff) {
        bestDiff = diff;
        bestExtra = inv;
      }
    }
    if (bestExtra != null) {
      picked.add(bestExtra);
      total += bestExtra.amountCents;
    }
  }
  return PackResult(picked, total, targetCents);
}

String invoicesToCsv(List<Invoice> invoices) {
  String esc(String v) =>
      v.contains(',') || v.contains('"') || v.contains('\n') || v.contains('\r')
          ? '"${v.replaceAll('"', '""')}"'
          : v;
  final rows = <String>[
    '发票号码,发票代码,开票日期,销售方,购买方,价税合计(元),税额(元),类别,状态,来源,文件名,备注',
    for (final i in invoices)
      [
        i.number,
        i.code,
        i.date,
        i.seller,
        i.buyer,
        (i.amountCents / 100).toStringAsFixed(2),
        (i.taxCents / 100).toStringAsFixed(2),
        i.category,
        switch (i.status) {
          InvoiceStatus.unused => '未报销',
          InvoiceStatus.selected => '已选入报销包',
          InvoiceStatus.reimbursed => '已报销',
        },
        i.source,
        i.fileName,
        i.note,
      ].map(esc).join(','),
  ];
  return rows.join('\r\n');
}

/// 标准 RFC 4180 CSV 解析器：支持 UTF-8 BOM、双引号内逗号、转义双引号 ""、以及引号内换行。
List<List<String>> parseCsvRows(String raw) {
  final text = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var inQuotes = false;

  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        cell.write(ch);
      }
    } else {
      if (ch == '"' && cell.isEmpty) {
        inQuotes = true;
      } else if (ch == ',') {
        row.add(cell.toString());
        cell.clear();
      } else if (ch == '\r' || ch == '\n') {
        if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') {
          i++;
        }
        row.add(cell.toString());
        cell.clear();
        if (row.any((c) => c.trim().isNotEmpty)) {
          rows.add(row);
        }
        row = <String>[];
      } else {
        cell.write(ch);
      }
    }
  }
  row.add(cell.toString());
  if (row.any((c) => c.trim().isNotEmpty)) {
    rows.add(row);
  }
  return rows;
}

InvoiceStatus _parseCsvStatus(String raw) {
  switch (raw.trim()) {
    case '已报销':
    case 'reimbursed':
      return InvoiceStatus.reimbursed;
    case '已选入报销包':
    case 'selected':
      return InvoiceStatus.selected;
    default:
      return InvoiceStatus.unused;
  }
}

/// 从 CSV 台账文本导入发票列表：完整保留逗号字段、状态（避免已报销变未报销）、来源、文件名与备注，
/// 并为每一行生成唯一不碰撞的 ID。
List<Invoice> importInvoicesFromCsv(
  String text, {
  required List<String> allowedCategories,
  String Function()? nextId,
}) {
  final idGen = nextId ?? generateInvoiceId;
  final rows = parseCsvRows(text);
  if (rows.length <= 1) return const [];

  final imported = <Invoice>[];
  for (final cells in rows.skip(1)) {
    if (cells.length < 6) continue;
    final seller = cells[3].trim();
    final rawCat = cells.length > 7 ? cells[7].trim() : '';
    final cat = allowedCategories.contains(rawCat)
        ? rawCat
        : guessCategory(seller);
    final status =
        cells.length > 8 ? _parseCsvStatus(cells[8]) : InvoiceStatus.unused;
    final source = cells.length > 9 && cells[9].trim().isNotEmpty
        ? cells[9].trim()
        : 'CSV';
    final fileName = cells.length > 10 ? cells[10].trim() : '';
    final note = cells.length > 11 ? cells[11].trim() : '';

    imported.add(
      Invoice(
        id: idGen(),
        number: cells[0].trim(),
        code: cells[1].trim(),
        date: cells[2].trim(),
        seller: seller,
        buyer: cells[4].trim(),
        amountCents: parseYuanToCents(cells[5]),
        taxCents: cells.length > 6 ? parseYuanToCents(cells[6]) : 0,
        category: cat,
        status: status,
        source: source,
        fileName: fileName,
        note: note,
      ),
    );
  }
  return imported;
}

/// 虚构示例发票（明确标注），让用户打开就能试凑票。
List<Invoice> sampleInvoices() {
  Invoice s(String id, String num, String date, String seller, double yuan,
          String cat) =>
      Invoice(
        id: id,
        number: num,
        date: date,
        seller: seller,
        buyer: '示例科技有限公司',
        amountCents: (yuan * 100).round(),
        category: cat,
        source: '示例',
        note: '虚构示例',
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

/// 按销售方/文本关键词猜类别（PDF / 粘贴 / OCR / CSV 通用），猜不中归其他。
String guessCategory(String text) {
  const rules = <String, List<String>>{
    '住宿': ['酒店', '宾馆', '民宿', '旅馆', '客栈', '住宿', '全季', '亚朵', '如家', '汉庭'],
    '餐饮': ['餐饮', '餐厅', '饭店', '火锅', '咖啡', '奶茶', '食品', '小吃', '食堂', '星巴克', '老乡鸡', '盒马'],
    '交通': ['打车', '出租', '滴滴', '高铁', '铁路', '航空', '机票', '客运', '地铁', '公交', '加油', '停车', '过路'],
    '差旅': ['旅行', '旅游', '票务', '行程单'],
    '办公': ['办公', '文具', '打印', '快递', '物流', '电脑', '软件', '通讯', '电信', '移动', '联通', '得力', '顺丰'],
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
const int maxDocumentBytes = 20 * 1024 * 1024; // 20MB

bool _bytesStartsWith(List<int> bytes, List<int> sig, [int offset = 0]) {
  if (bytes.length < offset + sig.length) return false;
  for (var i = 0; i < sig.length; i++) {
    if (bytes[offset + i] != sig[i]) return false;
  }
  return true;
}

String? validateImageBytes(List<int> bytes) {
  if (bytes.isEmpty) return '文件是空的';
  if (bytes.length > maxImageBytes) {
    return '图片 ${(bytes.length / 1024 / 1024).toStringAsFixed(1)}MB，超过 20MB 上限，请压缩后重试';
  }

  final isJpeg = _bytesStartsWith(bytes, [0xFF, 0xD8, 0xFF]);
  final isPng = _bytesStartsWith(bytes, [0x89, 0x50, 0x4E, 0x47]);
  final isWebp = _bytesStartsWith(bytes, [0x52, 0x49, 0x46, 0x46]) &&
      _bytesStartsWith(bytes, [0x57, 0x45, 0x42, 0x50], 8);
  if (isJpeg || isPng || isWebp) return null;
  if (_bytesStartsWith(bytes, [0x47, 0x49, 0x46])) {
    return 'GIF 不支持，请转成 JPG/PNG 截图';
  }
  if (_bytesStartsWith(bytes, [0x42, 0x4D])) {
    return 'BMP 不支持，请转成 JPG/PNG';
  }
  if (bytes.length > 12 &&
      String.fromCharCodes(bytes.sublist(4, 8)) == 'ftyp') {
    return 'HEIC/HEIF 不支持，请在相册里转成 JPG 后再选';
  }
  return '不是可识别的图片文件（仅支持 JPG/PNG/WebP）';
}

/// 文档上传校验（供 PDF / CSV / TXT 文件导入使用，绝不误用图片魔数校验）。
String? validateDocumentBytes(List<int> bytes, String? extension) {
  if (bytes.isEmpty) return '文件是空的';
  if (bytes.length > maxDocumentBytes) {
    return '文件 ${(bytes.length / 1024 / 1024).toStringAsFixed(1)}MB，超过 20MB 上限';
  }
  final ext = (extension ?? '').toLowerCase();
  if (ext == 'pdf') {
    if (!_bytesStartsWith(bytes, [0x25, 0x50, 0x44, 0x46, 0x2D])) {
      return '不是有效的 PDF 文件（缺少 %PDF- 文件头）';
    }
    return null;
  }
  if (ext == 'csv' || ext == 'txt') {
    if (_bytesStartsWith(bytes, [0x25, 0x50, 0x44, 0x46, 0x2D]) ||
        _bytesStartsWith(bytes, [0x89, 0x50, 0x4E, 0x47]) ||
        _bytesStartsWith(bytes, [0xFF, 0xD8, 0xFF]) ||
        _bytesStartsWith(bytes, [0x50, 0x4B, 0x03, 0x04])) {
      return '文件内容为二进制/图片，不是有效的文本或 CSV';
    }
    return null;
  }
  return '不支持的文件类型（仅支持 PDF / CSV / TXT）';
}
