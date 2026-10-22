import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:misnotas/editor/editor_screen.dart';
import 'package:misnotas/editor/instruments.dart';
import 'package:misnotas/editor/signatures.dart';
import 'package:misnotas/ink/recognize.dart';
import 'package:misnotas/ink/stroke.dart';
import 'package:misnotas/model/elements.dart';
import 'package:misnotas/model/notebook.dart';
import 'package:misnotas/model/paper.dart';
import 'package:misnotas/platform/tablet_mapper.dart';
import 'package:misnotas/render/raster.dart';
import 'package:misnotas/storage/library.dart';
import 'package:shared_preferences/shared_preferences.dart';

Stroke line(Offset a, Offset b) => Stroke(color: Colors.black, size: 4, kind: StrokeKind.pen, hasPressure: true)
  ..add(a, 0.5)
  ..add(b, 0.5)
  ..finish();

void main() {
  group('Stroke', () {
    final s = line(const Offset(0, 0), const Offset(100, 0));

    test('hitTest toca un punto sobre el segmento', () => expect(s.hitTest(const Offset(50, 3), 2), isTrue));
    test('hitTest no toca un punto lejano', () => expect(s.hitTest(const Offset(50, 30), 2), isFalse));
    test('hitTest no toca más allá del extremo', () => expect(s.hitTest(const Offset(120, 0), 2), isFalse));

    test('insideLasso', () {
      final lasso = Path()..addRect(const Rect.fromLTRB(-10, -10, 110, 10));
      expect(s.insideLasso(lasso), isTrue);
      expect(s.insideLasso(Path()..addRect(const Rect.fromLTRB(200, 200, 300, 300))), isFalse);
    });

    test('transformed escala alrededor del ancla y desplaza', () {
      final t = s.transformed(delta: const Offset(10, 5), scale: 2, anchor: Offset.zero);
      expect(t.points.last.dx, 210);
      expect(t.points.last.dy, 5);
      expect(t.size, 8);
    });

    test('JSON ida y vuelta', () {
      final back = Stroke.fromJson(s.toJson());
      expect(back.points.length, 2);
      expect(back.color, s.color);
      expect(back.points.last.dx, 100);
    });
  });

  group('recognizeShape', () {
    const c = Colors.black;
    List<Offset> circle(Offset ctr, double r) =>
        [for (var i = 0; i <= 40; i++) ctr + Offset.fromDirection(i * 2 * math.pi / 40, r)];
    List<Offset> poly(List<Offset> v) => [
          for (var i = 0; i < v.length; i++)
            for (var t = 0.0; t < 1; t += 0.1) Offset.lerp(v[i], v[(i + 1) % v.length], t)!,
          v.first,
        ];

    test('línea', () => expect(recognizeShape([for (var x = 0.0; x <= 100; x += 5) Offset(x, x * 0.5 + (x % 10 == 0 ? 1 : -1))], c, 2)?.type, ShapeType.line));
    test('círculo', () => expect(recognizeShape(circle(const Offset(50, 50), 40), c, 2)?.type, ShapeType.circle));
    test('rectángulo', () => expect(recognizeShape(poly(const [Offset(0, 0), Offset(120, 0), Offset(120, 60), Offset(0, 60)]), c, 2)?.type, ShapeType.rect));
    test('triángulo', () => expect(recognizeShape(poly(const [Offset(0, 100), Offset(100, 100), Offset(50, 0)]), c, 2)?.type, ShapeType.triangle));
    test('garabato no se reconoce', () => expect(recognizeShape(const [Offset(0, 0), Offset(50, 80), Offset(10, 90), Offset(90, 5), Offset(40, 40), Offset(100, 100)], c, 2), isNull));
  });

  test('ShapeElement JSON, hitTest y transformación', () {
    final sh = ShapeElement.create(ShapeType.rect, const Offset(0, 0), const Offset(100, 50), Colors.red, 2);
    final back = ShapeElement.fromJson(sh.toJson());
    expect(back.type, ShapeType.rect);
    expect(back.pts, sh.pts);
    expect(sh.hitTest(const Offset(50, 1), 3), isTrue);
    expect(sh.hitTest(const Offset(50, 25), 3), isFalse); // interior hueco
    expect(sh.transformed(delta: const Offset(10, 0)).pts.first, const Offset(10, 0));
  });

  test('containAspect encaja la proporción de la tableta centrada', () {
    final wide = containAspect(const Rect.fromLTWH(0, 0, 2000, 1000), 1.6);
    expect(wide, const Rect.fromLTWH(200, 0, 1600, 1000));
    final tall = containAspect(const Rect.fromLTWH(0, 0, 800, 1000), 1.6);
    expect(tall, const Rect.fromLTWH(0, 250, 800, 500));
  });

  test('paperGeometry de cuadrícula genera líneas dentro del área', () {
    var lines = 0;
    paperGeometry(PaperPattern.grid10, const Rect.fromLTWH(0, 0, 100 * mm, 50 * mm), Offset.zero,
        line: (_, _, _) => lines++, dot: (_, _) {});
    expect(lines, 11 + 6);
  });

  test('Library guarda y carga un cuaderno', () async {
    final dir = await Directory.systemTemp.createTemp('misnotas');
    addTearDown(() => dir.delete(recursive: true));
    final nb = Notebook.create(infinite: false, style: const PaperStyle(pattern: PaperPattern.dots, dark: true));
    nb.pages.first.strokes = [line(const Offset(1, 2), const Offset(3, 4))];
    final f = Library.freeNotebookFile(dir, 'Álgebra: tema 1');
    expect(f.path.endsWith('Álgebra tema 1.misnota'), isTrue);
    await Library.save(f, nb);
    final back = await Library.load(f);
    expect(back.pages.single.style.pattern, PaperPattern.dots);
    expect(back.pages.single.style.dark, isTrue);
    expect(back.pages.single.strokes.single.points.first.dx, 1);
    expect(back.pages.single.elements, isEmpty);
    expect(Library.freeNotebookFile(dir, 'Álgebra: tema 1').path.endsWith('(2).misnota'), isTrue);
  });

  testWidgets('dibujar crea un trazo y deshacer lo quita', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final nb = Notebook.create(infinite: false, style: const PaperStyle());
    await tester.pumpWidget(MaterialApp(home: EditorScreen(file: File('/nonexistent/x.misnota'), notebook: nb)));

    IconButton undoButton() => tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.undo));
    expect(undoButton().onPressed, isNull);

    final g = await tester.startGesture(const Offset(700, 500), kind: PointerDeviceKind.stylus);
    await g.moveTo(const Offset(800, 550));
    await g.up();
    await tester.pump();
    expect(nb.pages.first.strokes, hasLength(1));
    expect(undoButton().onPressed, isNotNull);

    await tester.tap(find.byTooltip('Deshacer'));
    await tester.pump();
    expect(nb.pages.first.strokes, isEmpty);

    // El dedo no dibuja (palm rejection).
    final t = await tester.startGesture(const Offset(700, 500), kind: PointerDeviceKind.touch);
    await t.moveTo(const Offset(750, 600));
    await t.up();
    await tester.pump();
    expect(nb.pages.first.strokes, isEmpty);
  });

  testWidgets('herramienta de figuras crea, edita y deshace', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final nb = Notebook.create(infinite: false, style: const PaperStyle());
    await tester.pumpWidget(MaterialApp(home: EditorScreen(file: File('/nonexistent/x.misnota'), notebook: nb)));

    await tester.tap(find.byTooltip('Figuras (F)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rectángulo'));
    await tester.pumpAndSettle();

    final g = await tester.startGesture(const Offset(600, 400), kind: PointerDeviceKind.stylus);
    await g.moveTo(const Offset(800, 500));
    await g.up();
    await tester.pump();
    final rect = nb.pages.first.elements.single as ShapeElement;
    expect(rect.type, ShapeType.rect);

    // Arrastrar la esquina final la mueve; la otra se queda.
    final end = await tester.startGesture(const Offset(800, 500), kind: PointerDeviceKind.stylus);
    await end.moveTo(const Offset(900, 600));
    await end.up();
    await tester.pump();
    final edited = nb.pages.first.elements.single as ShapeElement;
    expect(edited.pts.first, rect.pts.first);
    expect(edited.pts.last, isNot(rect.pts.last));

    await tester.tap(find.byTooltip('Deshacer'));
    await tester.pump();
    expect((nb.pages.first.elements.single as ShapeElement).pts.last, rect.pts.last);
    await tester.tap(find.byTooltip('Deshacer'));
    await tester.pump();
    expect(nb.pages.first.elements, isEmpty);
  });

  testWidgets('texto con LaTeX se compone fuera de pantalla', (tester) async {
    await tester.runAsync(() async {
      final t = TextElement(pos: Offset.zero, text: r'Área: $\frac{b \cdot h}{2}$', fontSize: 18, color: Colors.black);
      await RasterCache.instance.ensure(t);
      final img = RasterCache.instance.imageFor(t);
      expect(img, isNotNull);
      expect(t.size.width, greaterThan(40));
      expect(t.size.height, greaterThan(18));
      expect(img!.width, (t.size.width * RasterCache.textPixelRatio).ceil());
    });
  });

  test('imágenes se guardan como assets y vuelven al cargar', () async {
    final dir = await Directory.systemTemp.createTemp('misnotas');
    addTearDown(() => dir.delete(recursive: true));
    final nb = Notebook.create(infinite: true, style: const PaperStyle());
    final bytes = Uint8List.fromList(List.generate(64, (i) => i));
    nb.pages.first.elements = [
      ImageElement(id: 'abc', bytes: bytes, rect: const Rect.fromLTWH(1, 2, 30, 40)),
      TextElement(pos: const Offset(5, 5), text: r'$x^2$', fontSize: 12, color: Colors.blue),
    ];
    final f = File('${dir.path}/i.misnota');
    await Library.save(f, nb);
    final back = await Library.load(f);
    final img = back.pages.first.elements.whereType<ImageElement>().single;
    expect(img.bytes, bytes);
    expect(img.rect, const Rect.fromLTWH(1, 2, 30, 40));
    expect(back.pages.first.elements.whereType<TextElement>().single.text, r'$x^2$');
  });

  testWidgets('láser y tinta temporal no dejan trazos guardados', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final nb = Notebook.create(infinite: false, style: const PaperStyle());
    await tester.pumpWidget(MaterialApp(home: EditorScreen(file: File('/nonexistent/x.misnota'), notebook: nb)));

    for (final tip in ['Puntero láser (K)', 'Tinta temporal (G)']) {
      await tester.tap(find.byTooltip(tip));
      await tester.pump();
      final g = await tester.startGesture(const Offset(700, 500), kind: PointerDeviceKind.stylus);
      await g.moveTo(const Offset(800, 560));
      await g.up();
      await tester.pump(const Duration(seconds: 4));
      expect(nb.pages.first.strokes, isEmpty, reason: tip);
    }
  });

  test('Instrument: borde cercano, proyección y giro', () {
    final r = Instrument(InstrumentType.ruler, const Offset(100, 100));
    final edge = r.edgeNear(const Offset(100, 100 - 11 * mm - 3), 5)!;
    expect(Instrument.project(const Offset(120, 40), edge).dy, closeTo(100 - 11 * mm, 1e-9));
    expect(r.contains(const Offset(100, 100)), isTrue);
    r.angle = math.pi / 2;
    expect(r.toLocal(r.toWorld(const Offset(10, 20))).dx, closeTo(10, 1e-9));
    expect(r.degrees, 270);
  });

  testWidgets('la regla ajusta el trazo a su borde y se puede mover', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final nb = Notebook.create(infinite: false, style: const PaperStyle());
    await tester.pumpWidget(MaterialApp(home: EditorScreen(file: File('/nonexistent/x.misnota'), notebook: nb)));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.pump();

    // Borde superior de la regla: centro de la vista menos medio ancho (escala 2).
    final edgeY = 600 - 11 * mm * 2;
    final g = await tester.startGesture(Offset(700, edgeY - 10), kind: PointerDeviceKind.stylus);
    await g.moveTo(Offset(800, edgeY - 16));
    await g.moveTo(Offset(900, edgeY + 5));
    await g.up();
    await tester.pump();
    final ys = nb.pages.first.strokes.single.points.map((p) => p.dy).toSet();
    expect(ys, hasLength(1));

    // Arrastrar desde el centro mueve la regla, no dibuja.
    final m = await tester.startGesture(const Offset(800, 600), kind: PointerDeviceKind.stylus);
    await m.moveTo(const Offset(800, 700));
    await m.up();
    await tester.pump();
    expect(nb.pages.first.strokes, hasLength(1));
  });

  test('nota adhesiva conserva su tipo al guardar y transformar', () {
    final n = TextElement(pos: Offset.zero, text: 'Repasar', fontSize: 14, color: Colors.black, note: true);
    expect(TextElement.fromJson(n.toJson()).note, isTrue);
    expect(n.transformed(scale: 2).note, isTrue);
    expect(n.copyWith(text: 'x').note, isTrue);
  });

  test('las firmas se guardan en la biblioteca', () async {
    final dir = await Directory.systemTemp.createTemp('misnotas');
    addTearDown(() => dir.delete(recursive: true));
    SharedPreferences.setMockInitialValues({'libraryPath': dir.path});
    await SignatureStore.save([
      [line(const Offset(0, 0), const Offset(30, 10))],
    ]);
    final back = await SignatureStore.load();
    expect(back.single.single.points.last.dx, 30);
    expect(File('${dir.path}/.misnotas/firmas.json').existsSync(), isTrue);
  });

  testWidgets('Mover: arrastra objetos, desplaza en vacío; borrar página se deshace', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final nb = Notebook.create(infinite: false, style: const PaperStyle());
    await tester.pumpWidget(MaterialApp(home: EditorScreen(file: File('/nonexistent/x.misnota'), notebook: nb)));

    final d = await tester.startGesture(const Offset(700, 500), kind: PointerDeviceKind.stylus);
    await d.moveTo(const Offset(800, 500));
    await d.up();
    await tester.pump();
    final before = nb.pages.first.strokes.single.points.first;

    await tester.tap(find.byTooltip('Mover (V) · Espacio para desplazar'));
    await tester.pump();
    final m = await tester.startGesture(const Offset(750, 500), kind: PointerDeviceKind.mouse);
    await m.moveTo(const Offset(750, 600));
    await m.up();
    await tester.pump();
    final moved = nb.pages.first.strokes.single.points.first;
    expect(moved.dy, greaterThan(before.dy + 10));
    expect(moved.dx, closeTo(before.dx, 0.01));

    // En vacío desplaza la vista: no cambia el contenido.
    final pan = await tester.startGesture(const Offset(400, 900), kind: PointerDeviceKind.mouse);
    await pan.moveTo(const Offset(400, 700));
    await pan.up();
    await tester.pump();
    expect(nb.pages.first.strokes.single.points.first, moved);

    await tester.tap(find.byTooltip('Borrador (E)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Borrar toda la página'));
    await tester.pumpAndSettle();
    expect(nb.pages.first.strokes, isEmpty);
    await tester.tap(find.byTooltip('Deshacer'));
    await tester.pump();
    expect(nb.pages.first.strokes, hasLength(1));
  });
}
