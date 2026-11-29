import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:pdfrx/pdfrx.dart' as pdfrx;

import '../model/elements.dart';
import '../model/notebook.dart';

/// Textos (con LaTeX) e imágenes se dibujan como mapas de bits cacheados:
/// así el lienzo, las miniaturas, el PNG y el PDF usan el mismo camino.
/// Notifica cuando un mapa de bits termina de generarse.
class RasterCache extends ChangeNotifier {
  RasterCache._();
  static final instance = RasterCache._();

  /// Resolución de los textos: píxeles por punto.
  static const textPixelRatio = 4.0;

  final _texts = Expando<ui.Image>();
  final _images = Expando<ui.Image>(); // por bytes: copias movidas comparten bytes
  final _pending = Expando<Future<void>>();

  /// Mapa de bits listo o null (y lo encarga).
  ui.Image? imageFor(PageElement e) {
    final img = switch (e) {
      TextElement() => _texts[e],
      ImageElement() => _images[e.bytes],
      ShapeElement() => null,
    };
    if (img == null && e is! ShapeElement) ensure(e);
    return img;
  }

  Future<void> ensure(PageElement e) {
    final key = e is ImageElement ? e.bytes : e;
    return _pending[key] ??= _render(e).then((_) => notifyListeners());
  }

  // ---------- Páginas de PDF ----------

  final _pdfDocs = <String, Future<pdfrx.PdfDocument>>{};
  final _pdfPages = <String, ui.Image>{}; // orden de inserción = LRU: id:página:escala
  final _pdfPending = <String, Future<ui.Image?>>{};
  static const _maxPdfImages = 24;

  /// Resolución discreta para no re-renderizar en cada paso de zoom.
  static double _bucket(double pxPerPt) => pxPerPt <= 2.2 ? 2 : 4;

  /// Mejor imagen disponible de la página (encarga la resolución pedida).
  ui.Image? pdfPage(Notebook nb, PdfRef ref, double pxPerPt) {
    final b = _bucket(pxPerPt);
    final key = '${ref.id}:${ref.index}:$b';
    final hit = _pdfPages.remove(key);
    if (hit != null) {
      _pdfPages[key] = hit; // al final: usado recientemente
      return hit;
    }
    ensurePdfPage(nb, ref, b);
    return _pdfPages['${ref.id}:${ref.index}:2.0'] ?? _pdfPages['${ref.id}:${ref.index}:4.0'];
  }

  Future<ui.Image?> ensurePdfPage(Notebook nb, PdfRef ref, double pxPerPt) {
    final b = _bucket(pxPerPt);
    final key = '${ref.id}:${ref.index}:$b';
    if (_pdfPages[key] case final img?) return Future.value(img);
    final bytes = nb.pdfs[ref.id];
    if (bytes == null) return Future.value(null);
    return _pdfPending[key] ??= () async {
      try {
        final doc = await (_pdfDocs[ref.id] ??= openPdf(bytes));
        final page = doc.pages[ref.index];
        // Límite de ~4096 px por lado.
        final scale = b.clamp(0.5, 4096 / page.width.clamp(1, double.infinity));
        final w = (page.width * scale).round(), h = (page.height * scale).round();
        final raw = await page.render(fullWidth: w.toDouble(), fullHeight: h.toDouble(), width: w, height: h, backgroundColor: 0xFFFFFFFF);
        if (raw == null) return null;
        final img = await raw.createImage();
        raw.dispose();
        _pdfPages[key] = img;
        while (_pdfPages.length > _maxPdfImages) {
          _pdfPages.remove(_pdfPages.keys.first)?.dispose();
        }
        notifyListeners();
        return img;
      } finally {
        _pdfPending.remove(key);
      }
    }();
  }

  static Future<pdfrx.PdfDocument> openPdf(Uint8List bytes) async {
    await pdfrx.pdfrxFlutterInitialize();
    return pdfrx.PdfDocument.openData(bytes);
  }

  Future<void> ensureAll(Iterable<PageElement> elements) =>
      Future.wait([for (final e in elements) if (e is! ShapeElement) ensure(e)]);

  Future<void> _render(PageElement e) async {
    switch (e) {
      case TextElement():
        final text = richText(e.text, e.fontSize, e.color);
        final (image, size) = await rasterizeWidget(
          e.note ? noteBox(text, e.fontSize) : text,
          maxWidth: TextElement.maxWidth * e.fontSize / 16,
          pixelRatio: textPixelRatio,
        );
        e.size = size;
        _texts[e] = image;
      case ImageElement():
        final codec = await ui.instantiateImageCodec(e.bytes);
        _images[e.bytes] = (await codec.getNextFrame()).image;
      case ShapeElement():
        break;
    }
  }
}

/// Recuadro de nota adhesiva.
Widget noteBox(Widget child, double fontSize) => Container(
      constraints: BoxConstraints(minWidth: fontSize * 6),
      padding: EdgeInsets.all(fontSize * 0.6),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1A6),
        borderRadius: BorderRadius.circular(fontSize * 0.25),
        border: Border.all(color: const Color(0x33000000), width: 0.5),
      ),
      child: child,
    );

/// Texto con segmentos `$…$` compuestos como fórmulas.
Widget richText(String text, double fontSize, Color color) {
  final style = TextStyle(fontFamily: 'Roboto', fontSize: fontSize, color: color, height: 1.3);
  final parts = text.split(r'$');
  return Text.rich(
    TextSpan(
      style: style,
      children: [
        for (var i = 0; i < parts.length; i++)
          if (parts[i].isEmpty)
            const TextSpan()
          else if (i.isOdd && i < parts.length - 1)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Math.tex(
                parts[i],
                textStyle: style,
                mathStyle: MathStyle.text,
                onErrorFallback: (_) => Text('\$${parts[i]}\$', style: style.copyWith(color: Colors.red)),
              ),
            )
          else
            TextSpan(text: i.isOdd ? '\$${parts[i]}' : parts[i]),
      ],
    ),
  );
}

/// Compone un widget fuera de pantalla y lo convierte en imagen.
/// Devuelve la imagen y su tamaño lógico.
Future<(ui.Image, Size)> rasterizeWidget(Widget widget, {required double maxWidth, double pixelRatio = 3}) async {
  final boundary = RenderRepaintBoundary();
  final view = WidgetsBinding.instance.platformDispatcher.implicitView ??
      WidgetsBinding.instance.platformDispatcher.views.first;
  final renderView = RenderView(
    view: view,
    child: RenderPositionedBox(alignment: Alignment.topLeft, child: boundary),
    configuration: ViewConfiguration(
      logicalConstraints: BoxConstraints(maxWidth: maxWidth, maxHeight: 4000),
      physicalConstraints: BoxConstraints(maxWidth: maxWidth, maxHeight: 4000),
    ),
  );
  final pipeline = PipelineOwner()..rootNode = renderView;
  renderView.prepareInitialFrame();
  final focus = FocusManager();
  final build = BuildOwner(focusManager: focus);
  final root = RenderObjectToWidgetAdapter<RenderBox>(
    container: boundary,
    child: MediaQuery(
      data: const MediaQueryData(),
      child: Directionality(textDirection: TextDirection.ltr, child: widget),
    ),
  ).attachToRenderTree(build);
  build.buildScope(root);
  build.finalizeTree();
  pipeline
    ..flushLayout()
    ..flushCompositingBits()
    ..flushPaint();
  final size = boundary.size;
  final image = await boundary.toImage(pixelRatio: pixelRatio);
  focus.dispose();
  return (image, size);
}
