import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdfx/pdfx.dart';

import '../core/files.dart';
import '../theme/brand.dart';
import 'common.dart';

/// معاينة PDF داخل التطبيق قبل تنزيله أو إرساله (D185 (5)): يُعرض الملف كما سيُرسل (ورق الأكاديمية)،
/// ومنها «تنزيل» و«إرسال» بلا طلب جديد للخادم.
class PdfPreviewScreen extends StatefulWidget {
  const PdfPreviewScreen({super.key, required this.bytes, required this.name, required this.title});
  final Uint8List bytes;
  final String name;
  final String title;

  @override
  State<PdfPreviewScreen> createState() => _PdfPreviewScreenState();
}

class _PdfPreviewScreenState extends State<PdfPreviewScreen> {
  late final _controller = PdfControllerPinch(document: PdfDocument.openData(widget.bytes));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Brand.paper,
        body: Column(children: [
          AppHeader(title: widget.title, onBack: () => Navigator.maybePop(context)),
          Expanded(
            child: PdfViewPinch(
              controller: _controller,
              backgroundDecoration: const BoxDecoration(color: Brand.navyLight),
              builders: PdfViewPinchBuilders<DefaultBuilderOptions>(
                options: const DefaultBuilderOptions(),
                documentLoaderBuilder: (_) => const Center(child: CircularProgressIndicator(color: Brand.gold)),
                pageLoaderBuilder: (_) => const Center(child: CircularProgressIndicator(color: Brand.gold)),
                errorBuilder: (_, _) => const AsyncBody.empty('تعذّر عرض الملف؛ نزّله وافتحه'),
              ),
            ),
          ),
        ]),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(children: [
              Expanded(
                flex: 3,
                child: PrimaryButton(
                  label: 'إرسال',
                  icon: Icons.share,
                  onPressed: () => shareFile(widget.bytes, widget.name, mime: 'application/pdf', title: widget.title),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: OutlineBtn(
                  label: 'تنزيل',
                  icon: Icons.download,
                  onPressed: () async {
                    final saved = await downloadFile(widget.bytes, widget.name);
                    if (saved != null && context.mounted) showToast(context, 'حُفظ الملف');
                  },
                ),
              ),
            ]),
          ),
        ),
      );
}
