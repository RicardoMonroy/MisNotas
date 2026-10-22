import 'dart:ui';

import '../ink/stroke.dart';
import 'paper.dart';

class NotePage {
  NotePage({required this.style, List<Stroke>? strokes}) : strokes = strokes ?? [];

  PaperStyle style;

  /// Se reemplaza la lista entera en cada cambio (nunca se muta in situ),
  /// para que el historial y la caché de dibujo comparen por identidad.
  List<Stroke> strokes;

  Map<String, dynamic> toJson() => {
        'style': style.toJson(),
        'strokes': [for (final s in strokes) s.toJson()],
      };

  factory NotePage.fromJson(Map<String, dynamic> j) => NotePage(
        style: PaperStyle.fromJson(j['style'] as Map<String, dynamic>),
        strokes: [
          for (final s in j['strokes'] as List) Stroke.fromJson(s as Map<String, dynamic>),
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
    for (final s in pages[page].strokes) {
      r = r == null ? s.bounds : r.expandToInclude(s.bounds);
    }
    return r;
  }

  Map<String, dynamic> toJson() => {
        'format': formatVersion,
        'infinite': infinite,
        'pages': [for (final p in pages) p.toJson()],
      };

  factory Notebook.fromJson(Map<String, dynamic> j) {
    final v = j['format'] as int? ?? 0;
    if (v > formatVersion) {
      throw FormatException('Cuaderno creado con una versión más nueva (formato $v)');
    }
    return Notebook(
      infinite: j['infinite'] as bool? ?? false,
      pages: [for (final p in j['pages'] as List) NotePage.fromJson(p as Map<String, dynamic>)],
    );
  }
}
