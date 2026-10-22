import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_math_fork/flutter_math.dart';

import '../model/elements.dart';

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

  Future<void> ensureAll(Iterable<PageElement> elements) =>
      Future.wait([for (final e in elements) if (e is! ShapeElement) ensure(e)]);

  Future<void> _render(PageElement e) async {
    switch (e) {
      case TextElement():
        final (image, size) = await rasterizeWidget(
          richText(e.text, e.fontSize, e.color),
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

/// Texto con segmentos `$…$` compuestos como fórmulas.
Widget richText(String text, double fontSize, Color color) {
  final style = TextStyle(fontSize: fontSize, color: color, height: 1.3);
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
