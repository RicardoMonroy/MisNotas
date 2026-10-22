import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui';

import 'package:pdf/pdf.dart';

import '../model/elements.dart';
import '../model/notebook.dart';
import '../model/paper.dart';
import '../render/raster.dart';

/// PDF vectorial: papel y trazos como trazados, no como imagen.
Future<Uint8List> exportPdf(Notebook nb) async {
  final doc = PdfDocument();
  for (var i = 0; i < nb.pages.length; i++) {
    final page = nb.pages[i];
    final style = page.style;
    await RasterCache.instance.ensureAll(page.elements);
    final Rect area;
    final Offset origin;
    final Rect patternArea;
    if (nb.infinite) {
      area = (nb.inkBounds(i) ?? const Rect.fromLTWH(0, 0, 400, 300)).inflate(24);
      patternArea = area;
      origin = Offset.zero;
    } else {
      area = Offset.zero & page.size;
      final inner = pageInnerArea(style, page.size);
      patternArea = inner.area;
      origin = inner.origin;
    }

    final pdfPage = PdfPage(doc, pageFormat: PdfPageFormat(area.width, area.height));
    final g = pdfPage.getGraphics();
    // PDF tiene el origen abajo a la izquierda: invertimos Y.
    double x(double v) => v - area.left;
    double y(double v) => area.height - (v - area.top);

    void setColor(Color c, {bool stroke = false}) {
      g.setGraphicState(PdfGraphicState(opacity: c.a));
      final pc = PdfColor(c.r, c.g, c.b);
      stroke ? g.setStrokeColor(pc) : g.setFillColor(pc);
    }

    void clipTo(Rect r) {
      g.drawRect(x(r.left), y(r.bottom), r.width, r.height);
      g.clipPath();
    }

    setColor(style.background);
    g.drawRect(0, 0, area.width, area.height);
    g.fillPath();

    // PDF importado: se incrusta su página rasterizada (exportación aplanada).
    if (page.pdf != null) {
      final bg = await RasterCache.instance.ensurePdfPage(nb, page.pdf!, 4);
      if (bg != null) {
        final rgba = await bg.toByteData(format: ui.ImageByteFormat.rawRgba);
        g.drawImage(PdfImage(doc, image: rgba!.buffer.asUint8List(), width: bg.width, height: bg.height, alpha: false), 0, 0, area.width, area.height);
      }
    }

    g.saveContext();
    clipTo(patternArea);
    paperGeometry(
      style.pattern,
      patternArea,
      origin,
      line: (a, b, role) {
        setColor(lineColor(role, style.dark), stroke: true);
        g.setLineWidth(lineWidth(role));
        g.moveTo(x(a.dx), y(a.dy));
        g.lineTo(x(b.dx), y(b.dy));
        g.strokePath();
      },
      dot: (c, r) {
        setColor(lineColor(LineRole.major, style.dark));
        g.drawEllipse(x(c.dx), y(c.dy), r, r);
        g.fillPath();
      },
    );
    g.restoreContext();

    if (!nb.infinite && style.marginMm > 0 && style.pattern == PaperPattern.lined) {
      setColor(lineColor(LineRole.margin, style.dark), stroke: true);
      g.setLineWidth(lineWidth(LineRole.margin));
      g.moveTo(x(patternArea.left), 0);
      g.lineTo(x(patternArea.left), area.height);
      g.strokePath();
    }

    g.saveContext();
    clipTo(area);
    for (final e in page.elements) {
      switch (e) {
        case ShapeElement():
          setColor(e.color, stroke: true);
          g.setLineWidth(e.width);
          g.setLineCap(PdfLineCap.round);
          g.setLineJoin(PdfLineJoin.round);
          for (final line in e.polylines()) {
            if (line.length < 2) continue;
            g.moveTo(x(line.first.dx), y(line.first.dy));
            for (final pt in line.skip(1)) {
              g.lineTo(x(pt.dx), y(pt.dy));
            }
            g.strokePath();
          }
        case TextElement() || ImageElement():
          final img = RasterCache.instance.imageFor(e);
          if (img == null) continue;
          final rgba = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
          final pdfImg = PdfImage(doc, image: rgba!.buffer.asUint8List(), width: img.width, height: img.height);
          final b = e.bounds;
          g.drawImage(pdfImg, x(b.left), y(b.bottom), b.width, b.height);
      }
    }
    for (final s in page.strokes) {
      final o = s.outline;
      if (o.length < 3) continue;
      setColor(s.color);
      g.moveTo(x(o.first.dx), y(o.first.dy));
      for (final pt in o.skip(1)) {
        g.lineTo(x(pt.dx), y(pt.dy));
      }
      g.closePath();
      g.fillPath();
    }
    g.restoreContext();
  }
  return doc.save();
}
