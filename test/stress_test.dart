import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:invoice_pack/core.dart';

void main() {
  group('第1轮 多格式发票文本解析', () {
    test('数电票格式', () {
      final p = parseInvoiceText('''
电子发票（增值税专用发票）
发票号码：25312000000123456789
开票日期：2026年11月18日
购买方名称：南昌示例科技有限公司
销售方名称：江西示例酒店管理有限公司
价税合计（大写）壹仟零捌拾圆整（小写）¥1080.00
税额 ¥61.13
''');
      expect(p.number, '25312000000123456789');
      expect(p.date, '2026-11-18');
      expect(p.amountCents, 108000);
      expect(p.seller, contains('江西示例酒店'));
    });

    test('旧版增值税普通发票（代码+号码）', () {
      final p = parseInvoiceText('''
增值税普通发票
发票代码:036002100111
发票号码:87654321
开票日期:2026-10-09
销售方:示例餐饮有限公司
价税合计 ¥186.50
''');
      expect(p.code, '036002100111');
      expect(p.number, '87654321');
      expect(p.amountCents, 18650);
    });

    test('金额带千分位', () {
      final p = parseInvoiceText('发票号码:12345678 开票日期:2026/12/01 价税合计 ¥12,345.67');
      expect(p.amountCents, 1234567);
      expect(p.date, '2026-12-01');
    });

    test('全角冒号与空格', () {
      final p = parseInvoiceText('发票号码 ： 12345678\n开票日期 ： 2026 年 9 月 5 日\n价税合计 ： ¥99.90');
      expect(p.number, '12345678');
      expect(p.date, '2026-09-05');
      expect(p.amountCents, 9990);
    });

    test('只有合计金额字段', () {
      final p = parseInvoiceText('合计金额：¥450.00 发票号：99887766');
      expect(p.amountCents, 45000);
      expect(p.number, '99887766');
    });

    test('残缺文本不编造', () {
      final p = parseInvoiceText('这是一张模糊的截图文字');
      expect(p.amountCents, 0);
      expect(p.missing.length, greaterThanOrEqualTo(3));
    });
  });

  group('第2轮 凑票算法压力', () {
    test('随机池与暴力枚举最优一致（200轮）', () {
      final rnd = Random(42);
      for (var round = 0; round < 200; round++) {
        final n = 6 + rnd.nextInt(9);
        final pool = [
          for (var i = 0; i < n; i++)
            Invoice(id: '$i', amountCents: 100 + rnd.nextInt(90000)),
        ];
        final target = 5000 + rnd.nextInt(200000);
        final r = packInvoices(pool, target);
        var best = 0;
        for (var mask = 0; mask < (1 << n); mask++) {
          var sum = 0;
          for (var i = 0; i < n; i++) {
            if (mask & (1 << i) != 0) sum += pool[i].amountCents;
          }
          if (sum <= target && sum > best) best = sum;
        }
        expect(r.totalCents, best, reason: 'round $round target $target');
        expect(r.picked.fold(0, (s, i) => s + i.amountCents), r.totalCents);
      }
    });

    test('允许略超与暴力最优一致（100轮）', () {
      final rnd = Random(7);
      for (var round = 0; round < 100; round++) {
        final n = 6 + rnd.nextInt(8);
        final pool = [
          for (var i = 0; i < n; i++)
            Invoice(id: '$i', amountCents: 100 + rnd.nextInt(60000)),
        ];
        final target = 5000 + rnd.nextInt(150000);
        final r = packInvoices(pool, target, allowOver: true);
        var bestDiff = 1 << 62;
        for (var mask = 0; mask < (1 << n); mask++) {
          var sum = 0;
          for (var i = 0; i < n; i++) {
            if (mask & (1 << i) != 0) sum += pool[i].amountCents;
          }
          final d = (sum - target).abs();
          if (d < bestDiff) bestDiff = d;
        }
        expect(r.diffCents.abs(), bestDiff, reason: 'round $round');
      }
    });

    test('大池性能：200张凑5万', () {
      final rnd = Random(1);
      final pool = [
        for (var i = 0; i < 200; i++)
          Invoice(id: '$i', amountCents: 100 + rnd.nextInt(200000)),
      ];
      final sw = Stopwatch()..start();
      final r = packInvoices(pool, 5000000);
      sw.stop();
      expect(r.totalCents, lessThanOrEqualTo(5000000));
      expect(sw.elapsedMilliseconds, lessThan(5000));
    });

    test('边界：空池/零目标/单张超目标', () {
      expect(packInvoices([], 10000).picked, isEmpty);
      expect(packInvoices(sampleInvoices(), 0).picked, isEmpty);
      final r = packInvoices(
          [const Invoice(id: 'a', amountCents: 99900)], 10000);
      expect(r.picked, isEmpty);
      expect(r.totalCents, 0);
    });
  });

  group('第3轮 往返与查重', () {
    test('JSON 往返无损', () {
      final list = sampleInvoices();
      final back = (jsonDecode(jsonEncode(list.map((i) => i.toJson()).toList()))
              as List)
          .map((e) => Invoice.fromJson(e as Map<String, dynamic>))
          .toList();
      expect(back.length, list.length);
      expect(back.first.amountCents, list.first.amountCents);
      expect(back.last.number, list.last.number);
    });

    test('CSV 含逗号销售方转义', () {
      final csv = invoicesToCsv([
        const Invoice(
            id: '1', number: '123', seller: '示例,餐饮', amountCents: 10000),
      ]);
      expect(csv, contains('"示例,餐饮"'));
    });

    test('查重忽略空号码', () {
      final dups = findDuplicates([
        const Invoice(id: '1', amountCents: 100),
        const Invoice(id: '2', amountCents: 100),
      ]);
      expect(dups, isEmpty);
    });
  });
  group('第4轮 刁钻版式', () {
    test('价税合计金额在下一行', () {
      final p = parseInvoiceText('发票号码:12345678\n开票日期:2026-12-01\n价税合计（小写）\n¥2,580.00');
      expect(p.amountCents, 258000);
    });
    test('紧凑日期 20261201', () {
      final p = parseInvoiceText('开票日期:20261201 发票号码:12345678 价税合计¥100.00');
      expect(p.date, '2026-12-01');
    });
    test('税额出现在价税合计之前不误抓', () {
      final p = parseInvoiceText('税额 ¥61.13 金额 ¥1018.87 价税合计 ¥1080.00 发票号码:12345678');
      expect(p.amountCents, 108000);
      expect(p.taxCents, 6113);
    });
    test('销售方名称带括号', () {
      final p = parseInvoiceText('销售方名称:示例（南昌）餐饮有限公司\n发票号码:12345678 价税合计¥88.00');
      expect(p.seller, contains('示例（南昌）餐饮'));
    });
  });

  group('第5轮 OCR类别猜测与统计', () {
    test('按销售方猜类别', () {
      expect(guessCategory('江西示例酒店管理有限公司'), '住宿');
      expect(guessCategory('示例餐饮有限公司'), '餐饮');
      expect(guessCategory('滴滴出行'), '交通');
      expect(guessCategory('某未知公司'), '其他');
    });
    test('统计汇总', () {
      final stats = computeStats(sampleInvoices());
      expect(stats.count, 10);
      expect(stats.totalCents, 254950);
      expect(stats.byCategory['住宿'], 90000);
      expect(stats.byMonth['2026-12'], 254950);
      expect(stats.duplicateCount, 0);
    });
  });

  group('第6轮 图片上传校验', () {
    test('正常 JPG/PNG/WebP 文件头通过', () {
      expect(validateImageBytes([0xFF, 0xD8, 0xFF, 0xE0, 1, 2]), isNull);
      expect(validateImageBytes([0x89, 0x50, 0x4E, 0x47, 1, 2]), isNull);
      expect(
          validateImageBytes(
              [0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50]),
          isNull);
    });
    test('GIF/BMP/HEIC 被拒并说明', () {
      expect(validateImageBytes([0x47, 0x49, 0x46, 0x38]), contains('GIF'));
      expect(validateImageBytes([0x42, 0x4D, 1, 2]), contains('BMP'));
      expect(
          validateImageBytes(
              [0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70, 0x68, 0x65, 0x69, 0x63, 0]),
          contains('HEIC'));
    });
    test('空文件与文本伪装被拒', () {
      expect(validateImageBytes([]), contains('空'));
      expect(validateImageBytes('发票号码:123'.codeUnits), contains('不是可识别'));
    });
    test('超 20MB 被拒', () {
      final big = List<int>.filled(maxImageBytes + 1, 0);
      big[0] = 0xFF; big[1] = 0xD8; big[2] = 0xFF;
      expect(validateImageBytes(big), contains('20MB'));
    });
  });
}
