import 'package:flutter_test/flutter_test.dart';
import 'package:invoice_pack/core.dart';

void main() {
  test('无关的大额发票不会让小目标退化为贪心解', () {
    const pool = [
      Invoice(id: 'a', amountCents: 800),
      Invoice(id: 'b', amountCents: 600),
      Invoice(id: 'c', amountCents: 400),
      Invoice(id: 'large', amountCents: 2000001),
    ];
    final result = packInvoices(pool, 1000, allowOver: true);
    expect(result.totalCents, 1000);
    expect(result.picked.map((i) => i.id), ['b', 'c']);
    expect(packInvoices(pool.sublist(3), 1000, allowOver: true).picked, isEmpty);
  });

  test('解析电子发票文本', () {
    const text = '''
电子发票（普通发票）
发票号码:2611200000001234
开票日期:2026年12月05日
购买方名称:示例科技有限公司
销售方名称:示例酒店管理有限公司
价税合计（小写）¥520.00
税额 ¥29.43
''';
    final p = parseInvoiceText(text);
    expect(p.number, '2611200000001234');
    expect(p.date, '2026-12-05');
    expect(p.amountCents, 52000);
    expect(p.taxCents, 2943);
    expect(p.seller, contains('示例酒店'));
    expect(p.missing, isEmpty);
  });

  test('识别不了的字段如实报告缺失', () {
    final p = parseInvoiceText('随便一段没有发票信息的文字');
    expect(p.missing, contains('发票号码'));
    expect(p.missing, contains('价税合计'));
  });

  test('凑票正好凑满', () {
    final pool = sampleInvoices();
    // 860 + 520 + 240 + 380 = 2000
    final r = packInvoices(pool, 200000);
    expect(r.exact, isTrue);
    expect(r.totalCents, 200000);
  });

  test('凑票不超过目标取最接近', () {
    final pool = sampleInvoices();
    final r = packInvoices(pool, 100000);
    expect(r.totalCents, lessThanOrEqualTo(100000));
    expect(r.totalCents, greaterThan(95000));
  });

  test('允许略超取差额最小', () {
    final pool = [
      const Invoice(id: 'a', amountCents: 60000),
      const Invoice(id: 'b', amountCents: 50000),
    ];
    final under = packInvoices(pool, 100000);
    expect(under.totalCents, 60000);
    final closest = packInvoices(pool, 100000, allowOver: true);
    expect(closest.totalCents, 110000);
  });

  test('重复发票号检测', () {
    final list = [
      const Invoice(id: '1', number: '123', amountCents: 100),
      const Invoice(id: '2', number: '123', amountCents: 100),
      const Invoice(id: '3', number: '456', amountCents: 100),
      const Invoice(id: '4', amountCents: 100),
    ];
    final dups = findDuplicates(list);
    expect(dups.length, 1);
    expect(dups.first.length, 2);
  });

  test('CSV 导出含表头与金额', () {
    final csv = invoicesToCsv(sampleInvoices().take(2).toList());
    expect(csv, contains('发票号码'));
    expect(csv, contains('860.00'));
  });
}
