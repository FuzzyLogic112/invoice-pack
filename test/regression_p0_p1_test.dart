import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:invoice_pack/core.dart';
import 'package:invoice_pack/main.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('P0-1 文档上传校验（严禁误用图片魔数拦截 PDF/CSV/TXT）', () {
    test('合法 PDF/CSV/TXT 均通过校验', () {
      final pdfHeader = utf8.encode('%PDF-1.7\n1 0 obj\n<<>>\nendobj');
      final csvBytes = utf8.encode('\uFEFF发票号码,发票代码,开票日期,销售方,购买方,价税合计(元)\r\n123,,2026-12-01,酒店,公司,100.00');
      final txtBytes = utf8.encode('发票号码：26312000000881234561 价税合计 ¥1280.00');

      expect(validateDocumentBytes(pdfHeader, 'pdf'), isNull);
      expect(validateDocumentBytes(csvBytes, 'csv'), isNull);
      expect(validateDocumentBytes(txtBytes, 'txt'), isNull);
    });

    test('伪装 PDF、空文件、二进制伪装 CSV 及超 20MB 文件被拦截', () {
      expect(validateDocumentBytes([], 'pdf'), contains('空'));
      expect(validateDocumentBytes(utf8.encode('not a pdf'), 'pdf'), contains('%PDF-'));
      expect(validateDocumentBytes([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A], 'csv'), contains('二进制'));
      final big = List<int>.filled(maxDocumentBytes + 1, 0x20);
      big[0] = 0x25; big[1] = 0x50; big[2] = 0x44; big[3] = 0x46; big[4] = 0x2D;
      expect(validateDocumentBytes(big, 'pdf'), contains('20MB'));
    });
  });

  group('P0-2 & P1-4 凑票算法跨端安全、去重与大目标保护', () {
    test('allowOver=true 精确匹配与略超最优解均正确（不依赖 64-bit 移位）', () {
      final exact = packInvoices(sampleInvoices(), 200000, allowOver: true);
      expect(exact.exact, isTrue);
      expect(exact.totalCents, 200000);
      expect(exact.picked.length, greaterThan(0));

      final over = packInvoices(
        const [
          Invoice(id: 'a', amountCents: 60000),
          Invoice(id: 'b', amountCents: 50000),
        ],
        100000,
        allowOver: true,
      );
      expect(over.totalCents, 110000);
    });

    test('目标金额超 20 万元（250000 元）不越界崩溃且不提前退出仅选 1 张', () {
      final pool = sampleInvoices(); // 10 张合计 2549.50 元
      final res = packInvoices(pool, 25000000);
      expect(res.totalCents, 254950);
      expect(res.picked.length, 10);
    });

    test('超大目标且含 1 分零头（超出 DP 安全上限）安全降级为贪心不 OOM', () {
      final pool = [
        const Invoice(id: 'a', amountCents: 10000001),
        const Invoice(id: 'b', amountCents: 15000002),
        const Invoice(id: 'c', amountCents: 5000003),
      ];
      final res = packInvoices(pool, 25000003);
      expect(res.totalCents, 25000003);
      expect(res.picked.length, 2);
    });

    test('同发票号码重复票不会被同时凑入同一报销包', () {
      final pool = const [
        Invoice(id: 'd1', number: '26312000000881234561', amountCents: 100000),
        Invoice(id: 'd2', number: '26312000000881234561', amountCents: 100000),
        Invoice(id: 'u1', number: '26312000000881234562', amountCents: 50000),
      ];
      final res = packInvoices(pool, 200000);
      expect(res.totalCents, 150000);
      expect(res.picked.map((e) => e.number).toSet().length, res.picked.length);
    });

    test('红字冲红负数发票不参与凑票', () {
      final pool = const [
        Invoice(id: 'p1', number: '1001', amountCents: 52000),
        Invoice(id: 'r1', number: '1002', amountCents: -52000),
      ];
      final res = packInvoices(pool, 52000);
      expect(res.picked.length, 1);
      expect(res.picked.first.id, 'p1');
    });
  });

  group('P1-1 ID 唯一性与批量 CSV 导入不碰撞', () {
    test('连续同步生成 200 个 ID 零碰撞', () {
      final ids = {for (var i = 0; i < 200; i++) generateInvoiceId()};
      expect(ids.length, 200);
    });

    test('批量导入 60 行 CSV 生成 60 个互不相同的 ID', () {
      final buf = StringBuffer('发票号码,发票代码,开票日期,销售方,购买方,价税合计(元),税额(元),类别,状态,来源,文件名,备注\r\n');
      for (var i = 1; i <= 60; i++) {
        buf.writeln('2631200000099000${i.toString().padLeft(4, '0')},,2026-12-01,测试酒店,测试公司,100.00,6.00,住宿,未报销,CSV,f$i.pdf,');
      }
      final list = importInvoicesFromCsv(buf.toString(), allowedCategories: categories);
      expect(list.length, 60);
      expect(list.map((e) => e.id).toSet().length, 60);
    });
  });

  group('P1-2 真实中国电子发票 PDF / 文本解析回归', () {
    test('国税双栏数电票（购买方信息/销售方信息 + 名称）不误抓"信息"', () {
      const text = '''
电子发票（普通发票）
发票号码：26312000000881234561
开票日期：2026年12月08日
购买方信息
名称：上海智行科技有限公司
统一社会信用代码：91310115MA1K48921X
销售方信息
名称：上海全季酒店管理有限公司陆家嘴店
统一社会信用代码：91310115324290182E
合 计 ¥1207.55 ¥72.45
价税合计（大写）壹仟贰佰捌拾圆整    （小写）¥1280.00
''';
      final p = parseInvoiceText(text);
      expect(p.seller, '上海全季酒店管理有限公司陆家嘴店');
      expect(p.buyer, '上海智行科技有限公司');
      expect(p.amountCents, 128000);
      expect(p.taxCents, 7245);
      expect(p.missing, isEmpty);
    });

    test('PDF 同行双栏购买方与销售方不串栏', () {
      const text = '''
发票号码：26112000000991002344 开票日期：2026年12月12日
购买方名称：上海智行科技有限公司 销售方名称：北京滴滴出行科技有限公司
价税合计（大写）柒拾捌圆肆角整 （小写）¥78.40
''';
      final p = parseInvoiceText(text);
      expect(p.buyer, '上海智行科技有限公司');
      expect(p.seller, '北京滴滴出行科技有限公司');
      expect(p.amountCents, 7840);
    });

    test('大额发票超过 20 字中文大写仍正确提取价税合计', () {
      const text = '''
电子发票（增值税专用发票）
发票号码：26312000000881234562
开票日期：2026年12月10日
销售方名称：中国东方航空股份有限公司
价税合计（大写）壹万贰仟叁佰肆拾伍圆陆角柒分（小写）¥12,345.67
税额：¥1,019.37
''';
      final p = parseInvoiceText(text);
      expect(p.amountCents, 1234567);
      expect(p.taxCents, 101937);
      expect(p.missing, isEmpty);
    });

    test('红字冲红负数发票保留负号且标记 isRedLetter（严禁转成正数）', () {
      const text1 = '''
电子发票（普通发票）红字
发票号码：26312000000881234568
开票日期：2026年12月16日
销售方名称：上海亚朵酒店管理有限公司
价税合计（小写）¥-520.00
税额 ¥-29.43
''';
      final p1 = parseInvoiceText(text1);
      expect(p1.amountCents, -52000);
      expect(p1.taxCents, -2943);
      expect(p1.isRedLetter, isTrue);

      const text2 = '发票号码:12345678 开票日期:2026-12-16 销售方名称:测试酒店 价税合计 -¥520.00';
      final p2 = parseInvoiceText(text2);
      expect(p2.amountCents, -52000);
      expect(p2.isRedLetter, isTrue);
    });

    test('铁路电子客票提取票价与国铁销售方', () {
      const text = '''
电子发票（铁路电子客票）
发票号码：26119123456000098765
开票日期：2026年12月14日
购买方名称：上海智行科技有限公司
票价：￥553.00    不含税金额：507.34    税额：45.66
中国国家铁路集团有限公司
''';
      final p = parseInvoiceText(text);
      expect(p.amountCents, 55300);
      expect(p.taxCents, 4566);
      expect(p.seller, '中国国家铁路集团有限公司');
      expect(p.missing, isEmpty);
    });

    test('前部提示文字含"开票日期"不破坏后文真实日期提取', () {
      const text = '''
温馨提示：请核对开票日期是否在报销有效期内
发票号码：26312000000881234577
开票日期：2026年12月20日
销售方名称：上海盒马鲜生餐饮有限公司
价税合计 ¥238.90
''';
      final p = parseInvoiceText(text);
      expect(p.date, '2026-12-20');
      expect(p.amountCents, 23890);
    });
  });

  group('P1-3 RFC 4180 CSV 往返保留逗号、BOM 与报销状态', () {
    test('含逗号销售方、BOM 与已报销状态完整还原不串列', () {
      const csv = '\uFEFF发票号码,发票代码,开票日期,销售方,购买方,价税合计(元),税额(元),类别,状态,来源,文件名,备注\r\n'
          '26312000000770001001,,2026-12-01,"星巴克,上海陆家嘴店",上海智行科技有限公司,128.00,7.25,餐饮,已报销,PDF,sbux.pdf,"含逗号,备注"\r\n'
          '26312000000770001004,031002300111,2026-12-04,顺丰速运有限公司,上海智行科技有限公司,42.00,2.38,办公,已选入报销包,PDF,sf.pdf,合同寄送\r\n';
      final imported = importInvoicesFromCsv(csv, allowedCategories: categories);
      expect(imported.length, 2);
      expect(imported[0].seller, '星巴克,上海陆家嘴店');
      expect(imported[0].buyer, '上海智行科技有限公司');
      expect(imported[0].amountCents, 12800);
      expect(imported[0].taxCents, 725);
      expect(imported[0].status, InvoiceStatus.reimbursed);
      expect(imported[0].note, '含逗号,备注');
      expect(imported[1].status, InvoiceStatus.selected);

      // 二次导出再导入无损往返
      final exported = invoicesToCsv(imported);
      final roundTrip = importInvoicesFromCsv(exported, allowedCategories: categories);
      expect(roundTrip.length, 2);
      expect(roundTrip[0].seller, '星巴克,上海陆家嘴店');
      expect(roundTrip[0].status, InvoiceStatus.reimbursed);
      expect(roundTrip[1].status, InvoiceStatus.selected);
    });
  });

  group('P1-5 离线中文字体打包与 PDF 生成验证', () {
    testWidgets('内置 NotoSansSC-Regular.ttf 可 100% 离线加载并生成中文 PDF', (tester) async {
      final data = await rootBundle.load('assets/fonts/NotoSansSC-Regular.ttf');
      expect(data.lengthInBytes, greaterThan(100000));
      final font = pw.Font.ttf(data);
      final doc = pw.Document();
      doc.addPage(
        pw.Page(
          build: (_) => pw.Text(
            '报销发票清单 · 共 2 张 · 合计 ¥1280.00',
            style: pw.TextStyle(font: font, fontSize: 14),
          ),
        ),
      );
      final bytes = await doc.save();
      expect(bytes.length, greaterThan(2000));
    });

    testWidgets('已选入报销包的发票不会被再次凑票重复选中', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(const InvoicePackApp());
      await tester.pumpAndSettle();

      // 切到凑票页，用默认 2000 凑票并选入报销包
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('凑票'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始凑票'));
      await tester.pumpAndSettle();
      expect(find.textContaining('正好凑满'), findsOneWidget);

      await tester.tap(find.text('选入报销包'));
      await tester.pumpAndSettle();

      // 再次凑 2000 时，剩余未报销仅 ¥549.50，不应再选中已选入的 ¥2000
      await tester.tap(find.text('开始凑票'));
      await tester.pumpAndSettle();
      expect(find.textContaining('凑到 ¥549.50'), findsOneWidget);
    });
  });
}
