import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:misnotas/export/export.dart';
import 'package:misnotas/model/notebook.dart';
import 'package:misnotas/model/paper.dart';
import 'package:misnotas/render/raster.dart';
import 'package:pdf/pdf.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

/// Requiere libpdfium.so del build de Linux (`flutter build linux`); si no está, se omite.
const _pdfium = 'build/linux/x64/debug/bundle/lib/libpdfium.so';

void main() {
  final available = File(_pdfium).existsSync();

  testWidgets('PDF: abrir, renderizar fondo y exportar aplanado', (tester) async {
    Pdfrx.pdfiumModulePath = File(_pdfium).absolute.path;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => Directory.systemTemp.path,
    );
    await tester.runAsync(() async {
      // PDF de prueba con dos páginas de tamaños distintos.
      final src = pw.PdfDocument();
      pw.PdfPage(src, pageFormat: pw.PdfPageFormat.a4);
      pw.PdfPage(src, pageFormat: pw.PdfPageFormat.letter);
      final bytes = await src.save();

      final doc = await RasterCache.openPdf(bytes);
      expect(doc.pages, hasLength(2));
      expect(doc.pages[1].width, closeTo(612, 0.5));
      final nb = Notebook(
        infinite: false,
        pdfs: {'p': bytes},
        pages: [
          for (var i = 0; i < 2; i++)
            NotePage(
              style: const PaperStyle(pattern: PaperPattern.blank),
              pdf: (id: 'p', index: i),
              customSize: Size(doc.pages[i].width, doc.pages[i].height),
            ),
        ],
      );
      await doc.dispose();

      final img = await RasterCache.instance.ensurePdfPage(nb, nb.pages[0].pdf!, 2);
      expect(img!.width, closeTo(595 * 2, 2));

      final out = await exportPdf(nb);
      final back = await RasterCache.openPdf(out);
      expect(back.pages, hasLength(2));
      expect(back.pages[1].height, closeTo(792, 0.5));
      await back.dispose();
    });
  }, skip: !available);
}
