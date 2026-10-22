import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../ink/stroke.dart';
import '../render/page_render.dart';
import '../storage/library.dart';

/// Firmas guardadas en `<biblioteca>/.misnotas/firmas.json`: así se
/// sincronizan con la biblioteca. Cada firma es una lista de trazos con
/// origen en (0, 0).
class SignatureStore {
  static Future<File> _file() async => File(p.join((await Library.root()).path, '.misnotas', 'firmas.json'));

  static Future<List<List<Stroke>>> load() async {
    final f = await _file();
    if (!await f.exists()) return [];
    final raw = jsonDecode(await f.readAsString()) as List;
    return [
      for (final sig in raw) [for (final s in sig as List) Stroke.fromJson(s as Map<String, dynamic>)],
    ];
  }

  static Future<void> save(List<List<Stroke>> sigs) async {
    final f = await _file();
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode([
      for (final sig in sigs) [for (final s in sig) s.toJson()],
    ]));
    await tmp.rename(f.path);
  }
}

Rect strokesBounds(List<Stroke> strokes) => strokes.map((s) => s.bounds).reduce((a, b) => a.expandToInclude(b));

/// Hoja con las firmas guardadas. Devuelve la firma elegida (trazos) o null.
Future<List<Stroke>?> showSignatureSheet(BuildContext context, Color color) async {
  var sigs = await SignatureStore.load();
  if (!context.mounted) return null;
  return showModalBottomSheet<List<Stroke>>(
    context: context,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Firmas', style: Theme.of(c).textTheme.titleMedium),
              const SizedBox(height: 8),
              if (sigs.isEmpty) const Text('Aún no tienes firmas guardadas.'),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final sig in sigs)
                    GestureDetector(
                      onTap: () => Navigator.pop(c, sig),
                      onLongPress: () async {
                        sigs = [...sigs]..remove(sig);
                        await SignatureStore.save(sigs);
                        setS(() {});
                      },
                      child: Container(
                        width: 180,
                        height: 80,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          border: Border.all(color: Colors.black12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: CustomPaint(painter: _SigPreview(sig)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  FilledButton.icon(
                    icon: const Icon(Icons.draw_outlined),
                    label: const Text('Nueva firma'),
                    onPressed: () async {
                      final sig = await _drawSignature(c, color);
                      if (sig == null) return;
                      sigs = [...sigs, sig];
                      await SignatureStore.save(sigs);
                      setS(() {});
                    },
                  ),
                  const SizedBox(width: 12),
                  if (sigs.isNotEmpty)
                    Text('Mantén pulsada una firma para borrarla', style: Theme.of(c).textTheme.bodySmall),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _SigPreview extends CustomPainter {
  _SigPreview(this.sig);
  final List<Stroke> sig;

  @override
  void paint(Canvas canvas, Size size) {
    if (sig.isEmpty) return;
    final b = strokesBounds(sig);
    final k = (size.width - 16) / b.width < (size.height - 16) / b.height
        ? (size.width - 16) / b.width
        : (size.height - 16) / b.height;
    canvas.translate((size.width - b.width * k) / 2, (size.height - b.height * k) / 2);
    canvas.scale(k);
    canvas.translate(-b.left, -b.top);
    for (final s in sig) {
      paintStroke(canvas, s);
    }
  }

  @override
  bool shouldRepaint(_SigPreview old) => old.sig != sig;
}

/// Panel para dibujar una firma con lápiz, ratón o dedo.
Future<List<Stroke>?> _drawSignature(BuildContext context, Color color) {
  final strokes = <Stroke>[];
  Stroke? live;
  return showDialog<List<Stroke>>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setD) {
        double pressure(PointerEvent e) => e.kind != PointerDeviceKind.mouse && e.pressureMax > e.pressureMin
            ? ((e.pressure - e.pressureMin) / (e.pressureMax - e.pressureMin)).clamp(0.0, 1.0)
            : 0.5;
        return AlertDialog(
          title: const Text('Nueva firma'),
          content: Container(
            width: 520,
            height: 220,
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: Colors.black26),
              borderRadius: BorderRadius.circular(8),
            ),
            child: ClipRect(
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) => setD(() {
                  live = Stroke(
                    color: color,
                    size: 5,
                    kind: StrokeKind.pen,
                    hasPressure: e.kind != PointerDeviceKind.mouse && e.pressureMax > e.pressureMin,
                  )..add(e.localPosition, pressure(e));
                }),
                onPointerMove: (e) => setD(() => live?.add(e.localPosition, pressure(e))),
                onPointerUp: (_) => setD(() {
                  if (live case final s?) strokes.add(s..finish());
                  live = null;
                }),
                child: CustomPaint(
                  painter: _PadPainter([...strokes, ?live]),
                  child: const Center(
                    child: IgnorePointer(child: Text('Firma aquí', style: TextStyle(color: Colors.black12, fontSize: 28))),
                  ),
                ),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => setD(strokes.clear), child: const Text('Borrar')),
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
            FilledButton(
              onPressed: strokes.isEmpty
                  ? null
                  : () {
                      final b = strokesBounds(strokes);
                      Navigator.pop(c, [for (final s in strokes) s.transformed(delta: -b.topLeft)]);
                    },
              child: const Text('Guardar'),
            ),
          ],
        );
      },
    ),
  );
}

class _PadPainter extends CustomPainter {
  _PadPainter(this.strokes);
  final List<Stroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height * 0.72;
    canvas.drawLine(Offset(24, y), Offset(size.width - 24, y), Paint()..color = Colors.black26);
    for (final s in strokes) {
      paintStroke(canvas, s);
    }
  }

  @override
  bool shouldRepaint(_PadPainter old) => true;
}
