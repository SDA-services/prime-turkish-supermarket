import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../api.dart';
import '../shop.dart';
import '../theme.dart';

/// Invoice of a delivered order (and credit notes, if the shop gave money
/// back). The customer can save or send it as a PDF.
class InvoiceScreen extends StatefulWidget {
  const InvoiceScreen({super.key, required this.orderId, required this.orderCode});

  final int orderId;
  final String orderCode;

  @override
  State<InvoiceScreen> createState() => _InvoiceScreenState();
}

class _InvoiceScreenState extends State<InvoiceScreen> {
  List<Map<String, dynamic>>? _invoices;
  String? _error;
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final result = await Api.get('/v1/orders/${widget.orderId}/invoices');
      if (mounted) {
        setState(() => _invoices = (result['invoices'] as List<dynamic>).cast<Map<String, dynamic>>());
      }
    } on ApiException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    }
  }

  static String _money(Map<String, dynamic> invoice, num amount) {
    final decimals = invoice['decimals'] as int? ?? 2;
    return '${invoice['currency'] ?? 'AED'} ${(amount / _pow10(decimals)).toStringAsFixed(decimals)}';
  }

  static num _pow10(int n) => n == 0 ? 1 : 10 * _pow10(n - 1);

  static String _qty(num value) {
    final rounded = (value * 1000).round() / 1000;
    return rounded == rounded.roundToDouble() ? rounded.toInt().toString() : rounded.toString();
  }

  static String _date(Map<String, dynamic> invoice) {
    final time = DateTime.tryParse(invoice['issuedAt'] as String? ?? '')?.toLocal();
    if (time == null) {
      return '';
    }
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${time.day} ${months[time.month - 1]} ${time.year}, ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }

  /// One A4 page per document.
  Future<File> _pdf(List<Map<String, dynamic>> invoices) async {
    final doc = pw.Document();
    for (final invoice in invoices) {
      final seller = invoice['seller'] as Map<String, dynamic>? ?? const <String, dynamic>{};
      final lines = (invoice['lines'] as List<dynamic>).cast<Map<String, dynamic>>();
      final vatRate = invoice['vatRate'] as num? ?? 0;
      final rows = <List<String>>[
        for (final line in lines)
          [
            '${line['name']} ${line['unit'] ?? ''}'.trim(),
            _qty(line['quantity'] as num),
            _money(invoice, line['unitPrice'] as num),
            _money(invoice, line['amount'] as num),
          ],
        if ((invoice['deliveryFee'] as int? ?? 0) > 0) ['Delivery', '', '', _money(invoice, invoice['deliveryFee'] as int)],
      ];
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(40),
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(invoice['title'] as String? ?? 'Invoice', style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold)),
              pw.SizedBox(height: 8),
              pw.Text('Number: ${invoice['number']}'),
              pw.Text('Date: ${_date(invoice)}'),
              if (invoice['orderCode'] != null) pw.Text('Order: ${invoice['orderCode']}'),
              pw.SizedBox(height: 14),
              pw.Text('${seller['name'] ?? ''}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
              if ((seller['address'] as String? ?? '').isNotEmpty) pw.Text('${seller['address']}'),
              if ((seller['trn'] as String? ?? '').isNotEmpty) pw.Text('TRN ${seller['trn']}'),
              if ((seller['phone'] as String? ?? '').isNotEmpty) pw.Text('${seller['phone']}'),
              pw.SizedBox(height: 18),
              pw.TableHelper.fromTextArray(
                headers: const ['Item', 'Qty', 'Price', 'Amount'],
                data: rows,
                headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                cellAlignments: const {1: pw.Alignment.centerRight, 2: pw.Alignment.centerRight, 3: pw.Alignment.centerRight},
                border: null,
                headerDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(width: 0.8))),
              ),
              pw.Divider(),
              if (vatRate > 0) ...[
                _pdfSum('Total without VAT', _money(invoice, invoice['net'] as num)),
                _pdfSum('VAT ${_qty(vatRate)} %', _money(invoice, invoice['vat'] as num)),
              ],
              _pdfSum(invoice['kind'] == 'credit' ? 'Credited' : 'Total', _money(invoice, invoice['total'] as num), bold: true),
              if (vatRate == 0) pw.Padding(padding: const pw.EdgeInsets.only(top: 12), child: pw.Text('The seller is not registered for VAT.', style: const pw.TextStyle(fontSize: 9))),
            ],
          ),
        ),
      );
    }
    final folder = await getTemporaryDirectory();
    final file = File('${folder.path}/${widget.orderCode}-invoice.pdf');
    await file.writeAsBytes(await doc.save());
    return file;
  }

  static pw.Widget _pdfSum(String label, String value, {bool bold = false}) {
    final style = pw.TextStyle(fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal);
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(children: [pw.Expanded(child: pw.Text(label, style: style)), pw.Text(value, style: style)]),
    );
  }

  Future<void> _share() async {
    final invoices = _invoices;
    if (invoices == null || invoices.isEmpty || _sharing) {
      return;
    }
    setState(() => _sharing = true);
    try {
      final file = await _pdf(invoices);
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: 'application/pdf')], subject: 'Invoice ${invoices.first['number']}'));
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('The PDF could not be made: $error')));
      }
    } finally {
      if (mounted) {
        setState(() => _sharing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final invoices = _invoices;
    return DarkStatusIcons(
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: ListView(
          padding: EdgeInsets.fromLTRB(20, top + 12, 20, 24),
          children: [
            Row(
              children: [
                CircleButton(icon: 'chev_left', label: 'Back', onTap: () => Navigator.of(context).pop()),
                const SizedBox(width: 12),
                Expanded(child: Text('Invoice · #${widget.orderCode}', style: display(22))),
              ],
            ),
            const SizedBox(height: 12),
            SectionCard(
              color: const Color(0xFFFFF4D6),
              child: Text(
                'This invoice is deleted from your account ${Shop.privacyWeeks} weeks after the order. Save it as a PDF if you need it later.',
                style: body(14),
              ),
            ),
            const SizedBox(height: 12),
            if (_error != null)
              Text(_error!, style: body(15, color: const Color(0xFF9B1C13)))
            else if (invoices == null)
              Text('Loading …', style: body(15, color: AppColors.secondary))
            else if (invoices.isEmpty)
              Text('The invoice is made when your order is delivered.', style: body(15, color: AppColors.secondary))
            else
              for (final invoice in invoices) ...[_InvoiceCard(invoice: invoice), const SizedBox(height: 12)],
          ],
        ),
        bottomNavigationBar: invoices != null && invoices.isNotEmpty
            ? BottomBar(child: PrimaryButton(label: _sharing ? 'Making PDF …' : 'Save or Send as PDF', onTap: _sharing ? null : _share))
            : null,
      ),
    );
  }
}

class _InvoiceCard extends StatelessWidget {
  const _InvoiceCard({required this.invoice});

  final Map<String, dynamic> invoice;

  @override
  Widget build(BuildContext context) {
    final seller = invoice['seller'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    final lines = (invoice['lines'] as List<dynamic>).cast<Map<String, dynamic>>();
    final vatRate = invoice['vatRate'] as num? ?? 0;
    String money(num amount) => _InvoiceScreenState._money(invoice, amount);
    Widget sum(String label, String value, {bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Expanded(child: Text(label, style: body(15, color: bold ? AppColors.ink : AppColors.secondary, weight: bold ? FontWeight.w700 : FontWeight.w400))),
              Text(value, style: body(15, weight: bold ? FontWeight.w700 : FontWeight.w400)),
            ],
          ),
        );
    return SectionCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(invoice['title'] as String? ?? 'Invoice', style: display(20)),
          const SizedBox(height: 4),
          Text('${invoice['number']} · ${_InvoiceScreenState._date(invoice)}', style: body(14, color: AppColors.secondary)),
          const SizedBox(height: 10),
          Text('${seller['name'] ?? ''}', style: body(15, weight: FontWeight.w600)),
          if ((seller['address'] as String? ?? '').isNotEmpty) Text('${seller['address']}', style: body(14, color: AppColors.secondary)),
          if ((seller['trn'] as String? ?? '').isNotEmpty) Text('TRN ${seller['trn']}', style: body(14, color: AppColors.secondary)),
          const SizedBox(height: 12),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${_InvoiceScreenState._qty(line['quantity'] as num)} × ${line['name']}', style: body(15)),
                        Text(
                          [
                            if ((line['unit'] as String? ?? '').isNotEmpty) '${line['unit']}',
                            if ((line['quantity'] as num) < (line['ordered'] as num? ?? 0)) 'ordered ${_InvoiceScreenState._qty(line['ordered'] as num)}',
                          ].join(' · '),
                          style: body(13, color: AppColors.secondary),
                        ),
                      ],
                    ),
                  ),
                  Text(money(line['amount'] as num), style: body(15)),
                ],
              ),
            ),
          if ((invoice['deliveryFee'] as int? ?? 0) > 0) sum('Delivery', money(invoice['deliveryFee'] as int)),
          const Divider(height: 18),
          if (vatRate > 0) ...[
            sum('Total without VAT', money(invoice['net'] as num)),
            sum('VAT ${_InvoiceScreenState._qty(vatRate)} %', money(invoice['vat'] as num)),
          ],
          sum(invoice['kind'] == 'credit' ? 'Credited' : 'Total', money(invoice['total'] as num), bold: true),
        ],
      ),
    );
  }
}
