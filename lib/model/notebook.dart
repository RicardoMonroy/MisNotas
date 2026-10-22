import 'dart:typed_data';
import 'dart:ui';

import '../ink/stroke.dart';
import 'elements.dart';
import 'paper.dart';

/// Contenido editable de una página; el historial guarda estas instantáneas.
typedef PageContent = ({List<Stroke> strokes, List<PageElement> elements});

class NotePage {
  NotePage({required this.style, List<Stroke>? strokes, List<PageElement>? elements})
      : strokes = strokes ?? [],
        elements = elements ?? [];

  PaperStyle style;

  /// Se reemplaza la lista entera en cada cambio (nunca se muta in situ),
  /// para que el historial y la caché de dibujo comparen por identidad.
  List<Stroke> strokes;

  /// Figuras, textos e imágenes; se dibujan debajo de la tinta.
  List<PageElement> elements;

  PageContent get content => (strokes: strokes, elements: elements);
  set content(PageContent c) {
    strokes = c.strokes;
    elements = c.elements;
  }

  Map<String, dynamic> toJson() => {
        'style': style.toJson(),
        'strokes': [for (final s in strokes) s.toJson()],
        'elements': [for (final e in elements) e.toJson()],
      };

  factory NotePage.fromJson(Map<String, dynamic> j, Map<String, Uint8List> assets) => NotePage(
        style: PaperStyle.fromJson(j['style'] as Map<String, dynamic>),
        strokes: [
          for (final s in j['strokes'] as List) Stroke.fromJson(s as Map<String, dynamic>),
        ],
        elements: [
          for (final e in (j['elements'] as List?) ?? const [])
            ?PageElement.fromJson(e as Map<String, dynamic>, assets),
        ],
      );
}

class Notebook {
  Notebook({required this.infinite, required this.pages});

  factory Notebook.create({required bool infinite, required PaperStyle style}) =>
      Notebook(infinite: infinite, pages: [NotePage(style: style)]);

  static const formatVersion = 1;

  /// Lienzo infinito: una sola "página" sin límites; el papel cubre todo.
  final bool infinite;
  final List<NotePage> pages;

  /// Rectángulo de todos los trazos (para exportar el lienzo infinito).
  Rect? inkBounds(int page) {
    Rect? r;
    for (final b in [
      for (final s in pages[page].strokes) s.bounds,
      for (final e in pages[page].elements) e.bounds,
    ]) {
      r = r == null ? b : r.expandToInclude(b);
    }
    return r;
  }

  Map<String, dynamic> toJson() => {
        'format': formatVersion,
        'infinite': infinite,
        'pages': [for (final p in pages) p.toJson()],
      };

  /// Imágenes de todas las páginas (para guardarlas en el ZIP).
  Iterable<ImageElement> get images => pages.expand((p) => p.elements).whereType<ImageElement>();

  factory Notebook.fromJson(Map<String, dynamic> j, [Map<String, Uint8List> assets = const {}]) {
    final v = j['format'] as int? ?? 0;
    if (v > formatVersion) {
      throw FormatException('Cuaderno creado con una versión más nueva (formato $v)');
    }
    return Notebook(
      infinite: j['infinite'] as bool? ?? false,
      pages: [for (final p in j['pages'] as List) NotePage.fromJson(p as Map<String, dynamic>, assets)],
    );
  }
}
