// Genera las capturas de docs/screenshots/ con contenido de ejemplo.
// Solo corre a demanda:  SCREENSHOTS=1 flutter test test/docs_screenshots_test.dart
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:misnotas/editor/editor_screen.dart';
import 'package:misnotas/ink/stroke.dart';
import 'package:misnotas/library/library_screen.dart';
import 'package:misnotas/model/elements.dart';
import 'package:misnotas/model/notebook.dart';
import 'package:misnotas/model/paper.dart';
import 'package:misnotas/render/page_render.dart';
import 'package:misnotas/render/raster.dart';
import 'package:misnotas/storage/library.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _size = Size(1440, 900);
const _pixelRatio = 1.5;
final _out = Directory('docs/screenshots');

void main() {
  final enabled = Platform.environment['SCREENSHOTS'] == '1';

  setUpAll(() async {
    if (!enabled) return;
    await _loadFonts();
    _out.createSync(recursive: true);
  });

  testWidgets('editor: clase de función cuadrática', (tester) async {
    final nb = _quadratic();
    await _shoot(tester, 'editor.png', EditorScreen(file: File('/nonexistent/Función cuadrática.misnota'), notebook: nb), nb);
  }, skip: !enabled);

  testWidgets('editor: pizarra oscura con transportador', (tester) async {
    final nb = _geometry();
    await _shoot(tester, 'pizarra.png', EditorScreen(file: File('/nonexistent/Geometría.misnota'), notebook: nb), nb,
        before: () async {
      await tester.tap(find.byTooltip('Instrumentos (R)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Transportador'));
      await tester.pumpAndSettle();
      // Llevar el transportador (aparece centrado) al vértice derecho del triángulo.
      final g = await tester.startGesture(const Offset(720, 380), kind: PointerDeviceKind.mouse);
      await g.moveTo(const Offset(720 + 60, 380 + 272));
      await g.up();
      await tester.pump();
    });
  }, skip: !enabled);

  testWidgets('biblioteca', (tester) async {
    final dir = await tester.runAsync(() => Directory.systemTemp.createTemp('misnotas-docs'));
    addTearDown(() => dir!.deleteSync(recursive: true));
    SharedPreferences.setMockInitialValues({'libraryPath': dir!.path});
    await tester.runAsync(() async {
      Directory('${dir.path}/Cursos').createSync();
      Directory('${dir.path}/Exámenes').createSync();
      for (final (title, nb) in [
        ('Geometría', _geometry()),
        ('Álgebra', _algebra()),
        ('Función cuadrática', _quadratic()),
      ]) {
        final thumb = await renderPagePng(nb, 0, maxWidthPx: 360);
        await Library.save(File('${dir.path}/$title.misnota'), nb, thumbnail: thumb);
        await Future<void>.delayed(const Duration(milliseconds: 20)); // fechas distintas: orden estable
      }
    });
    await _shoot(tester, 'biblioteca.png', const LibraryScreen(), null);
  }, skip: !enabled);
}

Future<void> _shoot(WidgetTester tester, String name, Widget home, Notebook? nb, {Future<void> Function()? before}) async {
  // Los tests dibujan las sombras como bordes negros salvo que se reactiven.
  debugDisableShadows = false;
  addTearDown(() => debugDisableShadows = true);
  if (nb != null) SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = _size * _pixelRatio;
  tester.view.devicePixelRatio = _pixelRatio;
  addTearDown(tester.view.reset);
  if (nb != null) {
    await tester.runAsync(() => Future.wait([for (final p in nb.pages) RasterCache.instance.ensureAll(p.elements)]));
  }
  final key = GlobalKey();
  await tester.pumpWidget(RepaintBoundary(
    key: key,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF2F6FEB), useMaterial3: true),
      home: home,
    ),
  ));
  // Dejar terminar la E/S real (biblioteca, miniaturas) y redibujar.
  for (var i = 0; i < 15; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump();
  }
  // Decodificar las miniaturas (Image.memory) con tiempo real.
  await tester.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      await precacheImage((e.widget as Image).image, e);
    }
  });
  await tester.pump();
  await before?.call();
  await tester.pump();
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await tester.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: _pixelRatio);
    return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  });
  File('${_out.path}/$name').writeAsBytesSync(bytes!);
}

Future<void> _loadFonts() async {
  final flutter = Platform.environment['FLUTTER_ROOT']!;
  final material = '$flutter/bin/cache/artifacts/material_fonts';
  final katex = Directory('${Platform.environment['HOME']}/.pub-cache/hosted/pub.dev')
      .listSync()
      .whereType<Directory>()
      .lastWhere((d) => d.path.contains('flutter_math_fork-'));

  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
    await loader.load();
  }

  await load('Roboto', [for (final w in ['Regular', 'Medium', 'Bold']) '$material/Roboto-$w.ttf']);
  await load('MaterialIcons', ['$material/MaterialIcons-Regular.otf']);
  for (final f in Directory('${katex.path}/lib/katex_fonts/fonts').listSync().whereType<File>()) {
    final name = f.uri.pathSegments.last.replaceAll('.ttf', '');
    final family = name.substring(0, name.lastIndexOf('-'));
    await load('packages/flutter_math_fork/$family', [f.path]);
  }
}

// ---------- Contenido de ejemplo ----------

const _ink = Color(0xFF1F2328), _blue = Color(0xFF2F6FEB), _red = Color(0xFFD1242F), _green = Color(0xFF1A7F37);

/// Trazo "a mano": puntos de [f] en t∈[0,1] con presión y un temblor leve.
Stroke _hand(Offset Function(double t) f, {Color color = _ink, double size = 4, int n = 80, int seed = 1}) {
  final r = math.Random(seed);
  final s = Stroke(color: color, size: size, kind: StrokeKind.pen, hasPressure: true);
  for (var i = 0; i <= n; i++) {
    final t = i / n;
    s.add(f(t) + Offset(r.nextDouble() - 0.5, r.nextDouble() - 0.5) * 0.8, 0.45 + 0.4 * math.sin(math.pi * t));
  }
  return s..finish();
}

Stroke _marker(Offset a, Offset b) => Stroke(color: const Color(0xFFFFD33D).withValues(alpha: 0.45), size: 22, kind: StrokeKind.highlighter, hasPressure: false)
  ..add(a, 0.5)
  ..add(Offset.lerp(a, b, 0.5)!, 0.5)
  ..add(b, 0.5)
  ..finish();

TextElement _text(Offset pos, String text, double size, Color color) =>
    TextElement(pos: pos, text: text, fontSize: size, color: color);

Notebook _quadratic() {
  const style = PaperStyle(format: 'board', pattern: PaperPattern.cartesian);
  final o = pageInnerArea(style).origin;
  const u = 3 * 5 * mm; // 1 unidad = 3 cuadros
  Offset p(double x, double y) => o + Offset(x * u, -y * u);
  return Notebook(infinite: false, pages: [
    NotePage(
      style: style,
      strokes: [
        _marker(const Offset(36, 58), const Offset(300, 58)),
        _hand((t) {
          final x = -0.3 + t * 4.6;
          return p(x, (x - 2) * (x - 2) - 1);
        }, color: _blue, size: 5),
      ],
      elements: [
        _text(const Offset(36, 30), 'Función cuadrática', 30, _ink),
        _text(const Offset(36, 82), r'$f(x) = x^2 - 4x + 3$', 24, _blue),
        _text(const Offset(36, 124), r'$= (x - 2)^2 - 1$', 24, _blue),
        for (final x in [1.0, 3.0]) ShapeElement(type: ShapeType.circle, pts: [p(x, 0), p(x, 0) + const Offset(7, 0)], color: _green, width: 3),
        ShapeElement(type: ShapeType.circle, pts: [p(2, -1), p(2, -1) + const Offset(7, 0)], color: _red, width: 3),
        ShapeElement(type: ShapeType.arrow, pts: [p(4.2, -2.2), p(2.25, -1.1)], color: _red, width: 2.5),
        _text(p(4.3, -2), r'Vértice $V(2, -1)$', 18, _red),
        _text(p(4.6, 1.2), r'Raíces: $x_1 = 1,\ x_2 = 3$', 18, _green),
        TextElement(pos: const Offset(640, 40), text: r'Recuerda: $\Delta = b^2 - 4ac$', fontSize: 15, color: _ink, note: true),
      ],
    ),
  ]);
}

Notebook _geometry() {
  const style = PaperStyle(format: 'board', pattern: PaperPattern.dots, dark: true);
  const white = Color(0xFFF5F5F5), yellow = Color(0xFFFFD33D);
  const a = Offset(120, 430), b = Offset(520, 430), c = Offset(250, 170);
  return Notebook(infinite: false, pages: [
    NotePage(
      style: style,
      strokes: [
        _hand((t) => a + const Offset(34, 0).rotate(-t * 1.11), color: yellow, size: 3, n: 20, seed: 4),
      ],
      elements: [
        _text(const Offset(40, 30), 'Suma de ángulos interiores', 28, white),
        ShapeElement(type: ShapeType.triangle, pts: const [a, b, c], color: white, width: 3.5),
        _text(a + const Offset(40, -40), r'$\alpha$', 22, yellow),
        _text(b + const Offset(-62, -34), r'$\beta$', 22, yellow),
        _text(c + const Offset(-6, 28), r'$\gamma$', 22, yellow),
        _text(const Offset(600, 210), r'$\alpha + \beta + \gamma = 180^\circ$', 26, white),
      ],
    ),
  ]);
}

Notebook _algebra() {
  const style = PaperStyle(pattern: PaperPattern.lined, marginMm: 25);
  return Notebook(infinite: false, pages: [
    NotePage(style: style, elements: [
      _text(const Offset(90, 60), 'Productos notables', 26, _ink),
      _text(const Offset(90, 120), r'$(a + b)^2 = a^2 + 2ab + b^2$', 20, _blue),
      _text(const Offset(90, 170), r'$(a - b)^2 = a^2 - 2ab + b^2$', 20, _blue),
      _text(const Offset(90, 220), r'$(a + b)(a - b) = a^2 - b^2$', 20, _red),
    ]),
  ]);
}

extension on Offset {
  Offset rotate(double a) => Offset(dx * math.cos(a) - dy * math.sin(a), dx * math.sin(a) + dy * math.cos(a));
}
