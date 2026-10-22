import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:misnotas/editor/editor_screen.dart';
import 'package:misnotas/ink/stroke.dart';
import 'package:misnotas/model/notebook.dart';
import 'package:misnotas/model/paper.dart';
import 'package:misnotas/platform/tablet_mapper.dart';
import 'package:misnotas/storage/library.dart';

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
}
