import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../ink/stroke.dart';
import '../model/notebook.dart';
import '../model/paper.dart';

void paintStroke(Canvas canvas, Stroke s) {
  canvas.drawPath(s.path, Paint()..color = s.color);
}

/// Papel + trazos de una página, en coordenadas de página.
void paintPage(Canvas canvas, NotePage page, {Set<Stroke> hidden = const {}}) {
  paintPagePaper(canvas, page.style);
  canvas.save();
  canvas.clipRect(Offset.zero & page.style.size);
  for (final s in page.strokes) {
    if (!hidden.contains(s)) paintStroke(canvas, s);
  }
  canvas.restore();
}

/// Rasteriza una página (o, en lienzo infinito, el área con tinta) a PNG.
Future<Uint8List> renderPagePng(Notebook nb, int index, {double pixelsPerPoint = 2, double? maxWidthPx}) async {
  final page = nb.pages[index];
  final Rect area;
  if (nb.infinite) {
    area = (nb.inkBounds(index) ?? const Rect.fromLTWH(0, 0, 400, 300)).inflate(24);
  } else {
    area = Offset.zero & page.style.size;
  }
  var scale = pixelsPerPoint;
  if (maxWidthPx != null && area.width * scale > maxWidthPx) scale = maxWidthPx / area.width;

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.scale(scale);
  canvas.translate(-area.left, -area.top);
  if (nb.infinite) {
    final s = page.style;
    canvas.drawRect(area, Paint()..color = s.background);
    paintPattern(canvas, s.pattern, s.dark, area, Offset.zero);
    for (final st in page.strokes) {
      paintStroke(canvas, st);
    }
  } else {
    paintPage(canvas, page);
  }
  final image = await recorder.endRecording().toImage(
        (area.width * scale).ceil(),
        (area.height * scale).ceil(),
      );
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
