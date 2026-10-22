import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../ink/stroke.dart';
import '../model/elements.dart';
import '../model/notebook.dart';
import '../model/paper.dart';
import 'raster.dart';

void paintStroke(Canvas canvas, Stroke s) {
  canvas.drawPath(s.path, Paint()..color = s.color);
}

void paintElement(Canvas canvas, PageElement e) {
  switch (e) {
    case ShapeElement():
      canvas.drawPath(
        e.path(),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = e.width
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = e.color,
      );
    case TextElement():
      if (RasterCache.instance.imageFor(e) case final img?) _drawImage(canvas, img, e.bounds);
    case ImageElement():
      if (RasterCache.instance.imageFor(e) case final img?) _drawImage(canvas, img, e.rect);
  }
}

void _drawImage(Canvas canvas, ui.Image img, Rect dst) {
  canvas.drawImageRect(
    img,
    Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
    dst,
    Paint()..filterQuality = FilterQuality.medium,
  );
}

/// Elementos y trazos (sin papel), omitiendo los de [hidden].
void paintContent(Canvas canvas, NotePage page, {Set<Object> hidden = const {}}) {
  for (final e in page.elements) {
    if (!hidden.contains(e)) paintElement(canvas, e);
  }
  for (final s in page.strokes) {
    if (!hidden.contains(s)) paintStroke(canvas, s);
  }
}

/// Papel (o PDF de fondo) + contenido de una página, en coordenadas de página.
void paintPage(Canvas canvas, NotePage page, {Set<Object> hidden = const {}, ui.Image? background}) {
  paintPagePaper(canvas, page.style, pageSize: page.size, background: background);
  canvas.save();
  canvas.clipRect(Offset.zero & page.size);
  paintContent(canvas, page, hidden: hidden);
  canvas.restore();
}

/// Rasteriza una página (o, en lienzo infinito, el área con tinta) a PNG.
Future<Uint8List> renderPagePng(Notebook nb, int index, {double pixelsPerPoint = 2, double? maxWidthPx}) async {
  final page = nb.pages[index];
  await RasterCache.instance.ensureAll(page.elements);
  final background = page.pdf == null ? null : await RasterCache.instance.ensurePdfPage(nb, page.pdf!, pixelsPerPoint);
  final Rect area;
  if (nb.infinite) {
    area = (nb.inkBounds(index) ?? const Rect.fromLTWH(0, 0, 400, 300)).inflate(24);
  } else {
    area = Offset.zero & page.size;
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
    paintContent(canvas, page);
  } else {
    paintPage(canvas, page, background: background);
  }
  final image = await recorder.endRecording().toImage(
        (area.width * scale).ceil(),
        (area.height * scale).ceil(),
      );
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
