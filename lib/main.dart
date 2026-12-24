import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:printing/printing.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shared_preferences/shared_preferences.dart';

import 'core.dart';
import 'ocr/ocr.dart';

const categories = ['差旅', '住宿', '餐饮', '交通', '办公', '其他'];

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await pdfrxFlutterInitialize();
  runApp(const InvoicePackApp());
}

class InvoicePackApp extends StatelessWidget {
  const InvoicePackApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '凑票夹',
      debugShowCheckedModeBanner: false,
      // UI：Apple HIG 风格——iOS 分组背景、白色圆角卡片、系统蓝强调、
      // 无衬线大标题、胶囊按钮与分段式导航。
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFEAF1F7),
        colorScheme: const ColorScheme.light(
          primary: Color(0xFF3E7CB1),
          onPrimary: Colors.white,
          secondary: Color(0xFF3E7CB1),
          surface: Color(0xB3FFFFFF),
          onSurface: Color(0xFF22303C),
          onSurfaceVariant: Color(0xFF7C8FA3),
          outline: Color(0xCCFFFFFF),
          primaryContainer: Color(0xFFDCEBF6),
          onPrimaryContainer: Color(0xFF3E7CB1),
        ),
        fontFamily: 'NotoSansSC',
        fontFamilyFallback: const [
          'NotoSansSC', '-apple-system', 'SF Pro Text', 'PingFang SC',
          'Microsoft YaHei', 'sans-serif'
        ],
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          foregroundColor: Color(0xFF22303C),
          elevation: 0,
          scrolledUnderElevation: 0,
          titleTextStyle: TextStyle(
            color: Color(0xFF22303C),
            fontSize: 28,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
            fontFamily: 'NotoSansSC',
            fontFamilyFallback: ['NotoSansSC', 'PingFang SC', 'Microsoft YaHei', 'sans-serif'],
          ),
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          color: const Color(0xA6FFFFFF),
          margin: const EdgeInsets.only(bottom: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: Color(0xCCFFFFFF)),
          ),
        ),
        dividerTheme:
            const DividerThemeData(color: Color(0xFFE5E5EA), thickness: 0.5),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF3E7CB1),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12)),
            minimumSize: const Size(0, 48),
            textStyle: const TextStyle(
                fontFamily: 'NotoSansSC',
                fontSize: 16,
                fontWeight: FontWeight.w600),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFF3E7CB1),
            backgroundColor: const Color(0xA6FFFFFF),
            side: const BorderSide(color: Color(0xCCFFFFFF)),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12)),
            minimumSize: const Size(0, 48),
            textStyle: const TextStyle(fontFamily: 'NotoSansSC'),
          ),
        ),
        navigationBarTheme: const NavigationBarThemeData(
          backgroundColor: Color(0xCCF4F8FC),
          indicatorColor: Color(0xFFDCEBF6),
          elevation: 0,
          labelTextStyle: WidgetStatePropertyAll(TextStyle(
              fontFamily: 'NotoSansSC',
              fontSize: 11,
              fontWeight: FontWeight.w500)),
        ),
        chipTheme: ChipThemeData(
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(999)),
          side: BorderSide.none,
          backgroundColor: const Color(0x8CFFFFFF),
          selectedColor: const Color(0xFF3E7CB1),
          checkmarkColor: Colors.white,
          labelStyle: const TextStyle(
              fontFamily: 'NotoSansSC', fontSize: 14, color: Color(0xFF22303C)),
          secondaryLabelStyle: const TextStyle(
              fontFamily: 'NotoSansSC', fontSize: 14, color: Colors.white),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0x8CFFFFFF),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF3E7CB1), width: 1.5),
          ),
        ),
        switchTheme: SwitchThemeData(
          thumbColor: const WidgetStatePropertyAll(Colors.white),
          trackColor: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.selected)
                  ? const Color(0xFF5FA8A0)
                  : const Color(0xFFD7E3EE)),
        ),
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<Invoice> invoices = [];
  int tab = 0;
  final targetController = TextEditingController(text: '2000');
  bool allowOver = false;
  String? packCategory;
  PackResult? packResult;
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('invoices_v1');
    setState(() {
      if (raw == null) {
        invoices = sampleInvoices();
      } else {
        invoices = (jsonDecode(raw) as List)
            .map((e) => Invoice.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      loaded = true;
    });
    _save();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'invoices_v1', jsonEncode(invoices.map((i) => i.toJson()).toList()));
  }

  void _toast(String msg) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(msg)));
  }

  String get _newId => generateInvoiceId();

  String _buildParsedNote(ParsedInvoice parsed, {String prefix = ''}) {
    final parts = <String>[];
    if (parsed.isRedLetter || parsed.amountCents < 0) {
      parts.add('红字冲红（不参与凑票）');
    }
    if (parsed.missing.isNotEmpty) {
      parts.add('$prefix待补：${parsed.missing.join('、')}');
    } else if (prefix.isNotEmpty) {
      parts.add('${prefix.trim()}，请核对');
    }
    return parts.join('；');
  }

  // ---------- 导入 ----------
  Future<void> _importFiles() async {
    final result = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: ['pdf', 'txt', 'csv'],
      withData: true,
    );
    if (result == null) return;
    var added = 0, failed = 0;
    final rejected = <String>[];
    for (final file in result.files) {
      final bytes = file.bytes ?? const <int>[];
      final ext = file.extension?.toLowerCase() ?? '';
      final problem = validateDocumentBytes(bytes, ext);
      if (problem != null) {
        rejected.add('${file.name}：$problem');
        failed++;
        continue;
      }
      try {
        if (ext == 'pdf') {
          final doc = await PdfDocument.openData(file.bytes!);
          final buf = StringBuffer();
          try {
            for (final page in doc.pages) {
              final text = await page.loadText();
              buf.writeln(text?.fullText ?? '');
            }
          } finally {
            await doc.dispose();
          }
          final rawText = buf.toString();
          final parsed = parseInvoiceText(rawText);
          invoices.insert(
              0,
              Invoice(
                id: _newId,
                number: parsed.number,
                code: parsed.code,
                date: parsed.date,
                seller: parsed.seller,
                buyer: parsed.buyer,
                amountCents: parsed.amountCents,
                taxCents: parsed.taxCents,
                category: guessCategory('${parsed.seller} $rawText'),
                source: 'PDF',
                fileName: file.name,
                note: _buildParsedNote(parsed),
              ));
          added++;
        } else {
          final text = utf8.decode(file.bytes!, allowMalformed: true);
          if (ext == 'csv') {
            final imported = importInvoicesFromCsv(
              text,
              allowedCategories: categories,
              nextId: () => _newId,
            );
            for (final inv in imported) {
              invoices.insert(0, inv);
            }
            added += imported.length;
          } else {
            final parsed = parseInvoiceText(text);
            invoices.insert(
                0,
                Invoice(
                  id: _newId,
                  number: parsed.number,
                  code: parsed.code,
                  date: parsed.date,
                  seller: parsed.seller,
                  buyer: parsed.buyer,
                  amountCents: parsed.amountCents,
                  taxCents: parsed.taxCents,
                  category: guessCategory('${parsed.seller} $text'),
                  source: '文本',
                  fileName: file.name,
                  note: _buildParsedNote(parsed),
                ));
            added++;
          }
        }
      } catch (_) {
        failed++;
      }
    }
    setState(() {});
    _save();
    _toast(rejected.isNotEmpty
        ? '导入 $added 张；拒绝 ${rejected.length} 个：${rejected.first}'
        : '导入 $added 张${failed > 0 ? '，$failed 个文件解析失败' : ''}');
  }

  Future<void> _importImages() async {
    if (!ocrSupported) {
      _toast('OCR 识别在 Android/iOS 上可用；当前平台请粘贴发票文本或导入 PDF');
      return;
    }
    final result = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.image,
      withData: true,
    );
    if (result == null) return;
    var added = 0, failed = 0;
    final rejected = <String>[];
    for (final file in result.files) {
      final problem = validateImageBytes(file.bytes ?? const []);
      if (problem != null) {
        rejected.add('${file.name}：$problem');
        failed++;
        continue;
      }
      try {
        final text = await recognizeImageText(file.bytes!, file.name);
        if (text == null || text.trim().isEmpty) {
          failed++;
          continue;
        }
        final parsed = parseInvoiceText(text);
        invoices.insert(
            0,
            Invoice(
              id: _newId,
              number: parsed.number,
              code: parsed.code,
              date: parsed.date,
              seller: parsed.seller,
              buyer: parsed.buyer,
              amountCents: parsed.amountCents,
              taxCents: parsed.taxCents,
              category: guessCategory('${parsed.seller} $text'),
              source: 'OCR拍照/截图',
              fileName: file.name,
              note: _buildParsedNote(parsed, prefix: 'OCR 识别'),
            ));
        added++;
      } catch (_) {
        failed++;
      }
    }
    setState(() {});
    _save();
    _toast(rejected.isNotEmpty
        ? '添加 $added 张；拒绝 ${rejected.length} 张：${rejected.first}'
        : 'OCR 识别添加 $added 张${failed > 0 ? '，$failed 张未识别出文字' : ''}');
  }

  Future<void> _pasteInvoice() async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('粘贴发票文本'),
        content: TextField(
          controller: controller,
          maxLines: 10,
          decoration: const InputDecoration(
            hintText: '把电子发票的文字复制粘贴到这里，自动提取号码/日期/金额/销售方',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('解析添加')),
        ],
      ),
    );
    final rawText = controller.text;
    controller.dispose();
    if (ok != true || rawText.trim().isEmpty) return;
    final parsed = parseInvoiceText(rawText);
    setState(() {
      invoices.insert(
          0,
          Invoice(
            id: _newId,
            number: parsed.number,
            code: parsed.code,
            date: parsed.date,
            seller: parsed.seller,
            buyer: parsed.buyer,
            amountCents: parsed.amountCents,
            taxCents: parsed.taxCents,
            category: guessCategory('${parsed.seller} $rawText'),
            source: '粘贴',
            note: _buildParsedNote(parsed),
          ));
    });
    _save();
    _toast(parsed.missing.isEmpty
        ? (parsed.isRedLetter ? '已添加红字冲红发票（不参与凑票）' : '已添加，字段齐全')
        : '已添加，待补：${parsed.missing.join('、')}');
  }

  Future<void> _editInvoice([Invoice? existing]) async {
    final number = TextEditingController(text: existing?.number ?? '');
    final date = TextEditingController(text: existing?.date ?? '');
    final seller = TextEditingController(text: existing?.seller ?? '');
    final amount = TextEditingController(
        text: existing == null
            ? ''
            : (existing.amountCents / 100).toStringAsFixed(2));
    var category = existing?.category ?? '其他';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null ? '手动添加发票' : '编辑发票'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: number,
                  decoration: const InputDecoration(labelText: '发票号码')),
              TextField(
                  controller: date,
                  decoration:
                      const InputDecoration(labelText: '开票日期 yyyy-MM-dd')),
              TextField(
                  controller: seller,
                  decoration: const InputDecoration(labelText: '销售方')),
              TextField(
                  controller: amount,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration:
                      const InputDecoration(labelText: '价税合计（元）')),
              DropdownButtonFormField<String>(
                initialValue: category,
                decoration: const InputDecoration(labelText: '类别'),
                items: categories
                    .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                    .toList(),
                onChanged: (v) => setLocal(() => category = v ?? '其他'),
              ),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('保存')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    setState(() {
      if (existing == null) {
        invoices.insert(
            0,
            Invoice(
              id: _newId,
              number: number.text.trim(),
              date: date.text.trim(),
              seller: seller.text.trim(),
              amountCents: parseYuanToCents(amount.text),
              category: category,
            ));
      } else {
        final idx = invoices.indexWhere((i) => i.id == existing.id);
        invoices[idx] = Invoice(
          id: existing.id,
          number: number.text.trim(),
          code: existing.code,
          date: date.text.trim(),
          seller: seller.text.trim(),
          buyer: existing.buyer,
          amountCents: parseYuanToCents(amount.text),
          taxCents: existing.taxCents,
          category: category,
          source: existing.source,
          fileName: existing.fileName,
          status: existing.status,
          note: existing.note,
        );
      }
    });
    _save();
  }

  // ---------- 凑票 ----------
  void _runPack() {
    final target = parseYuanToCents(targetController.text);
    if (target <= 0) {
      _toast('先输入目标金额');
      return;
    }
    final pool = invoices
        .where((i) =>
            i.status == InvoiceStatus.unused &&
            i.amountCents > 0 &&
            (packCategory == null || i.category == packCategory))
        .toList();
    setState(() => packResult = packInvoices(pool, target, allowOver: allowOver));
  }

  void _confirmPack() {
    final result = packResult;
    if (result == null || result.picked.isEmpty) return;
    final ids = result.picked.map((i) => i.id).toSet();
    setState(() {
      invoices = invoices
          .map((i) => ids.contains(i.id)
              ? i.copyWith(status: InvoiceStatus.selected)
              : i)
          .toList();
      packResult = null;
    });
    _save();
    _toast('已选入报销包，共 ${fmtYuan(result.totalCents)}');
  }

  // ---------- 导出 ----------
  Future<void> _copyCsv(List<Invoice> list, String label) async {
    await Clipboard.setData(ClipboardData(text: invoicesToCsv(list)));
    _toast('$label CSV 已复制，可粘贴到 Excel');
  }

  Future<(pw.Font, pw.Font)> _loadPdfFontsOfflineFirst() async {
    try {
      final data = await rootBundle.load('assets/fonts/NotoSansSC-Regular.ttf');
      final font = pw.Font.ttf(data);
      return (font, font);
    } catch (_) {
      // 回退到在线字体
    }
    try {
      final regular = await PdfGoogleFonts.notoSansSCRegular();
      final bold = await PdfGoogleFonts.notoSansSCBold();
      return (regular, bold);
    } catch (_) {
      return (pw.Font.helvetica(), pw.Font.helveticaBold());
    }
  }

  Future<void> _printPack() async {
    final selected =
        invoices.where((i) => i.status == InvoiceStatus.selected).toList();
    if (selected.isEmpty) {
      _toast('报销包是空的，先去凑票');
      return;
    }
    try {
      final (font, bold) = await _loadPdfFontsOfflineFirst();
      final doc = pw.Document();
      final total = selected.fold(0, (s, i) => s + i.amountCents);
      doc.addPage(pw.MultiPage(
        build: (ctx) => [
          pw.Text('报销发票清单', style: pw.TextStyle(font: bold, fontSize: 20)),
          pw.SizedBox(height: 8),
          pw.Text('共 ${selected.length} 张 · 合计 ${fmtYuan(total)}',
              style: pw.TextStyle(font: font, fontSize: 12)),
          pw.SizedBox(height: 16),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(font: bold, fontSize: 10),
            cellStyle: pw.TextStyle(font: font, fontSize: 10),
            headers: ['发票号码', '开票日期', '销售方', '类别', '金额'],
            data: [
              for (final i in selected)
                [i.number, i.date, i.seller, i.category, fmtYuan(i.amountCents)],
            ],
          ),
        ],
      ));
      await Printing.layoutPdf(onLayout: (_) async => doc.save());
    } catch (e) {
      _toast('生成报销清单 PDF 失败：$e');
    }
  }

  // ---------- UI ----------
  @override
  Widget build(BuildContext context) {
    if (!loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final duplicates = findDuplicates(invoices);
    final dupNumbers = duplicates.expand((g) => g.map((i) => i.number)).toSet();
    final unused =
        invoices.where((i) => i.status == InvoiceStatus.unused).toList();
    final selected =
        invoices.where((i) => i.status == InvoiceStatus.selected).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('凑票夹'),
        actions: [
          IconButton(
            tooltip: '拍照/截图 OCR 识别',
            icon: const Icon(Icons.document_scanner_outlined),
            onPressed: _importImages,
          ),
          IconButton(
            tooltip: '粘贴发票文本',
            icon: const Icon(Icons.content_paste),
            onPressed: _pasteInvoice,
          ),
          IconButton(
            tooltip: '导入 PDF/CSV 文件',
            icon: const Icon(Icons.upload_file),
            onPressed: _importFiles,
          ),
          IconButton(
            tooltip: '手动添加',
            icon: const Icon(Icons.add),
            onPressed: () => _editInvoice(),
          ),
        ],
      ),
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFFDCE9F4),
              Color(0xFFF2F7FB),
              Color(0xFFE2EDF6),
              Color(0xFFF7FAFC),
            ],
            stops: [0.0, 0.38, 0.72, 1.0],
          ),
        ),
        child: Stack(children: [
          Positioned(
            top: -120, right: -80,
            child: Container(
              width: 340, height: 340,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [
                  Color(0x99FFFFFF), Color(0x00FFFFFF),
                ]),
              ),
            ),
          ),
          Positioned(
            bottom: 60, left: -140,
            child: Container(
              width: 420, height: 420,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [
                  Color(0x66B9D4EA), Color(0x00B9D4EA),
                ]),
              ),
            ),
          ),
          IndexedStack(
        index: tab,
        children: [
          _walletTab(dupNumbers, unused),
          _packTab(),
          _packListTab(selected),
          _statsTab(),
          ]),
        ]),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: [
          NavigationDestination(
              icon: const Icon(Icons.wallet_outlined),
              label: '发票夹 (${invoices.length})'),
          const NavigationDestination(
              icon: Icon(Icons.calculate_outlined), label: '凑票'),
          NavigationDestination(
              icon: const Icon(Icons.folder_outlined),
              label: '报销包 (${selected.length})'),
          const NavigationDestination(
              icon: Icon(Icons.bar_chart_outlined), label: '统计'),
        ],
      ),
    );
  }


  Widget _eyebrow(String en, String zh) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(children: [
        Text(en,
            style: const TextStyle(
              color: Color(0xFF3E7CB1),
              fontWeight: FontWeight.w600,
              fontSize: 17,
              
            )),
        const SizedBox(width: 10),
        Text(zh,
            style: const TextStyle(fontSize: 12, letterSpacing: 5)),
      ]),
    );
  }

  Widget _stageStrip(int current) {
    const stages = ['导入', '登记', '凑票', '查重', '导出'];
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        children: [
          for (var i = 0; i < stages.length; i++) ...[
            Text(stages[i],
                style: TextStyle(
                  fontSize: 13,
                  letterSpacing: 2,
                  fontWeight: i == current ? FontWeight.w600 : FontWeight.w400,
                  color: i == current
                      ? const Color(0xFF3E7CB1)
                      : i < current
                          ? const Color(0xFF22303C)
                          : const Color(0xFFA9BCCB),
                )),
            if (i < stages.length - 1)
              const Expanded(
                  child: Divider(indent: 8, endIndent: 8)),
          ],
        ],
      ),
    );
  }

  Widget _walletTab(Set<String> dupNumbers, List<Invoice> unused) {
    final totalUnused = unused.fold(0, (s, i) => s + i.amountCents);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _eyebrow('Invoice Wallet', '发票夹'),
        _stageStrip(1),
        Card(
          child: ListTile(
            title: Text('未报销 ${unused.length} 张 · ${fmtYuan(totalUnused)}'),
            subtitle: Text(
              dupNumbers.isEmpty
                  ? '数据只存在本设备，不上传。示例发票可长按删除。'
                  : '警告：${dupNumbers.length} 个发票号码重复，谨防重复报销',
              style: dupNumbers.isEmpty
                  ? null
                  : const TextStyle(
                      color: Color(0xFFB3261E), fontWeight: FontWeight.w600),
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (invoices.isEmpty)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Text('还没有发票。点右上角导入 PDF、粘贴文本或手动添加。',
                textAlign: TextAlign.center),
          ),
        for (final inv in invoices)
          Card(
            child: ListTile(
              onLongPress: () async {
                final del = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('删除发票'),
                    content: Text(
                        '确认删除「${inv.seller.isEmpty ? '未填销售方' : inv.seller} · ${fmtYuan(inv.amountCents)}」？'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('取消')),
                      FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('删除')),
                    ],
                  ),
                );
                if (del == true) {
                  setState(() {
                    invoices.removeWhere((i) => i.id == inv.id);
                    packResult = null;
                  });
                  _save();
                }
              },
              leading: CircleAvatar(
                backgroundColor: const Color(0xFFDCEBF6),
                foregroundColor: const Color(0xFF3E7CB1),
                child: Text(inv.category.characters.first),
              ),
              title: Text(
                  '${inv.seller.isEmpty ? '未填销售方' : inv.seller} · ${fmtYuan(inv.amountCents)}'),
              subtitle: Text([
                if (inv.date.isNotEmpty) inv.date,
                if (inv.number.isNotEmpty) '号码 ${inv.number}',
                inv.source,
                if (inv.status == InvoiceStatus.selected) '已选入报销包',
                if (inv.status == InvoiceStatus.reimbursed) '已报销',
                if (dupNumbers.contains(inv.number)) '号码重复',
                if (inv.note.isNotEmpty) inv.note,
              ].join(' · ')),
              trailing: PopupMenuButton<String>(
                onSelected: (v) {
                  setState(() {
                    if (v == 'edit') _editInvoice(inv);
                    if (v == 'delete') {
                      invoices.removeWhere((i) => i.id == inv.id);
                      _save();
                    }
                    if (v == 'toggle') {
                      final idx = invoices.indexWhere((i) => i.id == inv.id);
                      invoices[idx] = inv.copyWith(
                          status: inv.status == InvoiceStatus.reimbursed
                              ? InvoiceStatus.unused
                              : InvoiceStatus.reimbursed);
                      _save();
                    }
                  });
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('编辑')),
                  PopupMenuItem(
                      value: 'toggle',
                      child: Text(inv.status == InvoiceStatus.reimbursed
                          ? '恢复未报销'
                          : '标记已报销')),
                  const PopupMenuItem(value: 'delete', child: Text('删除')),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _packTab() {
    final result = packResult;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _eyebrow('Packing', '凑票'),
        _stageStrip(2),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('输入要凑的目标金额，自动从未报销发票里挑组合',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: targetController,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      decoration: const InputDecoration(
                        labelText: '目标金额（元）',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                      onPressed: _runPack, child: const Text('开始凑票')),
                ]),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  ChoiceChip(
                    label: const Text('全部类别'),
                    selected: packCategory == null,
                    onSelected: (_) => setState(() => packCategory = null),
                  ),
                  for (final c in categories)
                    ChoiceChip(
                      label: Text(c),
                      selected: packCategory == c,
                      onSelected: (_) => setState(() => packCategory = c),
                    ),
                ]),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('允许略超目标（取差额最小）'),
                  value: allowOver,
                  onChanged: (v) => setState(() => allowOver = v),
                ),
              ],
            ),
          ),
        ),
        if (result != null) ...[
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              title: Text(result.exact
                  ? '正好凑满 ${fmtYuan(result.totalCents)}'
                  : '凑到 ${fmtYuan(result.totalCents)}，差 ${fmtYuan(result.diffCents.abs())}${result.diffCents > 0 ? '（超出）' : ''}'),
              subtitle: Text('共 ${result.picked.length} 张'),
              trailing: FilledButton(
                onPressed: result.picked.isEmpty ? null : _confirmPack,
                child: const Text('选入报销包'),
              ),
            ),
          ),
          for (final inv in result.picked)
            Card(
              child: ListTile(
                title: Text('${inv.seller} · ${fmtYuan(inv.amountCents)}'),
                subtitle: Text('${inv.date} · ${inv.category} · ${inv.number}'),
              ),
            ),
        ],
      ],
    );
  }


  Widget _statsTab() {
    final stats = computeStats(invoices);
    final maxCat = stats.byCategory.values.fold(0, (a, b) => a > b ? a : b);
    final months = stats.byMonth.entries.toList()
      ..sort((a, b) => b.key.compareTo(a.key));
    final maxMonth = stats.byMonth.values.fold(0, (a, b) => a > b ? a : b);
    Widget bar(String label, int cents, int max) {
      final ratio = max <= 0 ? 0.0 : (cents / max).clamp(0.0, 1.0);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(label),
            Text(fmtYuan(cents),
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ]),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 8,
              backgroundColor: const Color(0x8CFFFFFF),
              color: const Color(0xFF3E7CB1),
            ),
          ),
        ]),
      );
    }

    return ListView(padding: const EdgeInsets.all(16), children: [
      _eyebrow('Statistics', '统计'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('全部发票 ${stats.count} 张 · ${fmtYuan(stats.totalCents)}',
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(
                '未报销 ${stats.byStatusCount[InvoiceStatus.unused] ?? 0} 张 ${fmtYuan(stats.byStatusCents[InvoiceStatus.unused] ?? 0)}'),
            Text(
                '已选入报销包 ${stats.byStatusCount[InvoiceStatus.selected] ?? 0} 张 ${fmtYuan(stats.byStatusCents[InvoiceStatus.selected] ?? 0)}'),
            Text(
                '已报销 ${stats.byStatusCount[InvoiceStatus.reimbursed] ?? 0} 张 ${fmtYuan(stats.byStatusCents[InvoiceStatus.reimbursed] ?? 0)}'),
            if (stats.duplicateCount > 0)
              Text('重复发票号码 ${stats.duplicateCount} 组，谨防重复报销',
                  style: const TextStyle(color: Color(0xFFB3261E))),
          ]),
        ),
      ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('按类别',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            for (final c in categories)
              if ((stats.byCategory[c] ?? 0) > 0)
                bar(c, stats.byCategory[c]!, maxCat),
          ]),
        ),
      ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('按月份',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            for (final e in months) bar(e.key, e.value, maxMonth),
          ]),
        ),
      ),
    ]);
  }

  Widget _packListTab(List<Invoice> selected) {
    final total = selected.fold(0, (s, i) => s + i.amountCents);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _eyebrow('Reimbursement', '报销包'),
        _stageStrip(4),
        Card(
          child: ListTile(
            title: Text('报销包 ${selected.length} 张 · ${fmtYuan(total)}'),
            subtitle: const Text('确认无误后打印清单或复制 CSV 交财务'),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: _printPack,
            icon: const Icon(Icons.print),
            label: const Text('打印报销清单 PDF'),
          ),
          OutlinedButton.icon(
            onPressed: () => _copyCsv(selected, '报销包'),
            icon: const Icon(Icons.copy),
            label: const Text('复制报销包 CSV'),
          ),
          OutlinedButton.icon(
            onPressed: () => _copyCsv(invoices, '全部发票'),
            icon: const Icon(Icons.table_view),
            label: const Text('复制全部台账 CSV'),
          ),
          OutlinedButton.icon(
            onPressed: selected.isEmpty
                ? null
                : () {
                    setState(() {
                      invoices = invoices
                          .map((i) => i.status == InvoiceStatus.selected
                              ? i.copyWith(status: InvoiceStatus.reimbursed)
                              : i)
                          .toList();
                    });
                    _save();
                    _toast('已标记为已报销');
                  },
            icon: const Icon(Icons.done_all),
            label: const Text('整包标记已报销'),
          ),
        ]),
        const SizedBox(height: 8),
        for (final inv in selected)
          Card(
            child: ListTile(
              title: Text('${inv.seller} · ${fmtYuan(inv.amountCents)}'),
              subtitle: Text('${inv.date} · ${inv.category} · ${inv.number}'),
              trailing: IconButton(
                tooltip: '移出报销包',
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () {
                  setState(() {
                    final idx = invoices.indexWhere((i) => i.id == inv.id);
                    invoices[idx] =
                        inv.copyWith(status: InvoiceStatus.unused);
                  });
                  _save();
                },
              ),
            ),
          ),
      ],
    );
  }
}
