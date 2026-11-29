import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../export/export.dart';
import '../ink/recognize.dart';
import '../ink/stroke.dart';
import '../model/elements.dart';
import '../model/notebook.dart';
import '../model/paper.dart';
import '../platform/tablet_mapper.dart';
import '../render/page_render.dart';
import '../render/raster.dart';
import '../storage/library.dart';
import 'instruments.dart';
import 'paper_sheet.dart';
import 'signatures.dart';
import 'text_dialog.dart';

enum Tool { pen, highlighter, eraser, lasso, shape, text, laser, fadeInk, hand }

enum _InkMode {
  draw,
  erase,
  lasso,
  selMove,
  selScale,
  shapeCreate,
  shapeHandle,
  shapeMove,
  textTap,
  laser,
  instrMove,
  instrRotate,
  ignore,
}

class EditorScreen extends StatefulWidget {
  const EditorScreen({super.key, required this.file, required this.notebook});
  final File file;
  final Notebook notebook;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const _colors = [
    Color(0xFF1F2328),
    Color(0xFF2F6FEB),
    Color(0xFFD1242F),
    Color(0xFF1A7F37),
    Color(0xFFBF8700),
    Color(0xFFFFFFFF),
  ];
  static const _sizes = [1.5, 3.0, 6.0];
  static const _pageGap = 32.0;

  late final Notebook nb = widget.notebook;

  // Vista: pantalla = mundo * _scale + _pan.
  double _scale = 1;
  Offset _pan = Offset.zero;
  Size _viewSize = Size.zero;
  double _dpr = 1;
  bool _fitted = false;
  List<Rect> _pageRects = [];

  /// Repinta las páginas (vista o contenido cambió) sin reconstruir widgets.
  final _committed = ValueNotifier<int>(0);

  /// Repinta lo efímero: trazo en curso, lazo, selección.
  final _overlay = ValueNotifier<int>(0);

  Tool _tool = Tool.pen;
  Color _color = _colors.first;
  double _size = _sizes[1];
  bool _fingerDraws = false;

  // Historial: por cada cambio, el contenido previo de las páginas tocadas.
  final List<Map<int, PageContent>> _undo = [];
  final List<Map<int, PageContent>> _redo = [];

  // Entrada.
  final Map<int, Offset> _panPointers = {};
  int? _inkPointer;
  _InkMode? _mode;
  int? _livePage;
  Stroke? _live;
  List<Offset> _lasso = [];

  /// Contenido previo de las páginas que un gesto modifica en vivo (borrador, figuras).
  Map<int, PageContent>? _gestureBefore;
  Offset _dragStart = Offset.zero;
  Timer? _holdTimer;
  Offset _holdAnchor = Offset.zero;

  // Figuras.
  ShapeType _shapeType = ShapeType.rect;
  int? _shapePage;
  ShapeElement? _activeShape;
  int _handle = 0;
  double _lastPanZoomScale = 1;

  // Selección (coordenadas de página).
  int? _selPage;
  List<Stroke> _sel = [];
  List<PageElement> _selEls = [];
  Object _selKey = Object(); // cambia con cada selección (clave de caché)
  Rect _selBounds = Rect.zero;
  Offset _selDelta = Offset.zero;
  double _selScale = 1;
  PageContent _clipboard = (strokes: const [], elements: const []);

  // Guardado.
  Timer? _saveTimer;
  Future<void> _saving = Future.value();
  bool _dirty = false;

  var _pictureCache = Expando<(Object, Object, Object, Object, ui.Picture)>();

  // Presentación: rastro del láser (pantalla) y tinta que se desvanece.
  static const _laserLife = Duration(milliseconds: 900);
  static const _fadeDelay = Duration(milliseconds: 2500);
  static const _fadeLife = Duration(milliseconds: 700);
  final List<(Offset, Duration)> _laser = [];
  final List<(int, Stroke, Duration)> _fading = [];
  late final Ticker _ticker = createTicker(_onTick);
  final _clock = Stopwatch()..start();
  bool _presenting = false;

  // Instrumento (regla, escuadra, transportador).
  Instrument? _instrument;
  (Offset, Offset)? _snapEdge; // borde al que se ajusta el trazo actual (mundo)
  final Map<int, Offset> _instrPointers = {}; // dedos moviendo/girando el instrumento
  double _rotateOffset = 0;

  // Tableta gráfica (Hyprland).
  TabletMapMode _tabletMode = TabletMapMode.off;
  Rect? _tabletRegion; // en coordenadas de la vista
  Timer? _tabletPoll;
  Timer? _tabletDebounce;
  final Set<PointerDeviceKind> _loggedKinds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    RasterCache.instance.addListener(_onRasterReady);
    _layoutPages();
    _loadPenPrefs();
    if (TabletMapper.supported) {
      TabletMapper.instance.loadMode().then((m) {
        if (mounted) _setTabletMode(m, persist: false);
      });
      _committed.addListener(() {
        if (_tabletMode == TabletMapMode.page) _scheduleTabletUpdate();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    RasterCache.instance.removeListener(_onRasterReady);
    _ticker.dispose();
    _saveNow();
    _tabletPoll?.cancel();
    _tabletDebounce?.cancel();
    if (_tabletMode != TabletMapMode.off) TabletMapper.instance.restore();
    _committed.dispose();
    _overlay.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _saveNow();
  }

  /// Un texto o imagen terminó de componerse: rehacer las Pictures cacheadas.
  void _onRasterReady() {
    _pictureCache = Expando();
    _committed.value++;
    _overlay.value++;
  }

  // ---------- Geometría ----------

  void _layoutPages() {
    if (nb.infinite) {
      _pageRects = [const Rect.fromLTRB(-1e9, -1e9, 1e9, 1e9)];
      return;
    }
    var y = 0.0;
    _pageRects = [
      for (final p in nb.pages)
        () {
          final s = p.size;
          final r = Rect.fromLTWH(-s.width / 2, y, s.width, s.height);
          y += s.height + _pageGap;
          return r;
        }(),
    ];
  }

  Offset _pageOrigin(int i) => nb.infinite ? Offset.zero : _pageRects[i].topLeft;

  Offset _toWorld(Offset screen) => (screen - _pan) / _scale;

  Offset _toPage(int i, Offset screen) => _toWorld(screen) - _pageOrigin(i);

  int? _pageAt(Offset screen) {
    if (nb.infinite) return 0;
    final w = _toWorld(screen);
    for (var i = 0; i < _pageRects.length; i++) {
      if (_pageRects[i].contains(w)) return i;
    }
    return null;
  }

  /// Página más cercana al centro de la pantalla.
  int get _currentPage {
    if (nb.infinite) return 0;
    final c = _toWorld(_viewSize.center(Offset.zero));
    var best = 0;
    var bestDist = double.infinity;
    for (var i = 0; i < _pageRects.length; i++) {
      final r = _pageRects[i];
      final d = c.dy < r.top ? r.top - c.dy : (c.dy > r.bottom ? c.dy - r.bottom : 0.0);
      if (d < bestDist) {
        bestDist = d;
        best = i;
      }
    }
    return best;
  }

  void _fitIfNeeded(Size size) {
    if (size != _viewSize && _tabletMode != TabletMapMode.off) _scheduleTabletUpdate();
    _viewSize = size;
    if (_fitted || size.isEmpty) return;
    _fitted = true;
    if (nb.infinite) {
      _scale = 1;
      _pan = nb.pages.first.style.pattern == PaperPattern.cartesian ? size.center(Offset.zero) : const Offset(48, 96);
    } else {
      final w = _pageRects.first.width;
      _scale = ((size.width - 32) / w).clamp(0.2, 2.0);
      _pan = Offset(size.width / 2, 88);
    }
  }

  void _zoomAround(Offset focal, double factor) {
    final newScale = (_scale * factor).clamp(0.2, 6.0);
    final world = _toWorld(focal);
    _scale = newScale;
    _pan = focal - world * _scale;
    _committed.value++;
  }

  // ---------- Historial y guardado ----------

  void _commit(int page, {List<Stroke>? strokes, List<PageElement>? elements}) {
    final p = nb.pages[page];
    final before = {page: p.content};
    p.content = (strokes: strokes ?? p.strokes, elements: elements ?? p.elements);
    _pushHistory(before);
  }

  /// Guarda el contenido de [page] antes de modificarlo en vivo durante un gesto.
  void _rememberBefore(int page) => _gestureBefore!.putIfAbsent(page, () => nb.pages[page].content);

  void _pushHistory(Map<int, PageContent> before) {
    _undo.add(before);
    _redo.clear();
    _contentChanged();
  }

  void _contentChanged() {
    _committed.value++;
    _overlay.value++;
    _scheduleSave();
    setState(() {});
  }

  void _swapHistory(List<Map<int, PageContent>> from, List<Map<int, PageContent>> to) {
    if (from.isEmpty) return;
    _clearSelection();
    _activeShape = null;
    final snap = from.removeLast();
    to.add({for (final k in snap.keys) k: nb.pages[k].content});
    snap.forEach((k, v) => nb.pages[k].content = v);
    _contentChanged();
  }

  void _undoAction() => _swapHistory(_undo, _redo);
  void _redoAction() => _swapHistory(_redo, _undo);

  void _scheduleSave() {
    _dirty = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 1500), _saveNow);
  }

  Future<void> _saveNow() {
    _saveTimer?.cancel();
    if (!_dirty) return _saving;
    _dirty = false;
    return _saving = _saving.then((_) async {
      try {
        final thumb = await renderPagePng(nb, 0, maxWidthPx: 360);
        await Library.save(widget.file, nb, thumbnail: thumb);
      } catch (e) {
        _dirty = true;
        if (mounted) _snack('No se pudo guardar: $e');
      }
    });
  }

  void _snack(String msg) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  // ---------- Selección ----------

  Offset get _selAnchor => _selBounds.topLeft;

  Rect get _selRectNow => Rect.fromLTWH(
    _selAnchor.dx + _selDelta.dx,
    _selAnchor.dy + _selDelta.dy,
    _selBounds.width * _selScale,
    _selBounds.height * _selScale,
  );

  void _select(int page, List<Stroke> strokes, [List<PageElement> elements = const []]) {
    final empty = strokes.isEmpty && elements.isEmpty;
    _selPage = empty ? null : page;
    _sel = strokes;
    _selEls = elements;
    _selKey = Object();
    _selDelta = Offset.zero;
    _selScale = 1;
    _selBounds = empty
        ? Rect.zero
        : [
            for (final s in strokes) s.bounds,
            for (final e in elements) e.bounds,
          ].reduce((a, b) => a.expandToInclude(b));
    _committed.value++;
    _overlay.value++;
    setState(() {});
  }

  void _clearSelection() {
    if (_selPage != null) _select(0, []);
  }

  /// Sustituye en la página los trazos/elementos seleccionados por su versión
  /// transformada y deja seleccionados los nuevos.
  void _replaceSelection(Stroke Function(Stroke) fs, PageElement Function(PageElement) fe) {
    final page = _selPage!;
    final sm = {for (final s in _sel) s: fs(s)};
    final em = {for (final e in _selEls) e: fe(e)};
    final p = nb.pages[page];
    _commit(page, strokes: [for (final s in p.strokes) sm[s] ?? s], elements: [for (final e in p.elements) em[e] ?? e]);
    _select(page, sm.values.toList(), em.values.toList());
  }

  void _applySelectionTransform() => _replaceSelection(
    (s) => s.transformed(delta: _selDelta, scale: _selScale, anchor: _selAnchor),
    (e) => e.transformed(delta: _selDelta, scale: _selScale, anchor: _selAnchor),
  );

  void _recolorSelection(Color c) => _replaceSelection(
    (s) => s.transformed(color: s.kind == StrokeKind.highlighter ? c.withValues(alpha: 0.35) : c),
    (e) => e.transformed(color: c),
  );

  void _deleteSelection() {
    if (_selPage == null) return;
    final page = _selPage!;
    final gone = <Object>{..._sel, ..._selEls};
    final p = nb.pages[page];
    _commit(
      page,
      strokes: p.strokes.where((s) => !gone.contains(s)).toList(),
      elements: p.elements.where((e) => !gone.contains(e)).toList(),
    );
    _clearSelection();
  }

  void _copySelection() {
    if (_selPage == null) return;
    _clipboard = (strokes: _sel, elements: _selEls);
    setState(() {});
  }

  void _paste() {
    final (:strokes, :elements) = _clipboard;
    if (strokes.isEmpty && elements.isEmpty) return;
    final page = _currentPage;
    final bounds = [
      for (final s in strokes) s.bounds,
      for (final e in elements) e.bounds,
    ].reduce((a, b) => a.expandToInclude(b));
    final delta = _toPage(page, _viewSize.center(Offset.zero)) - bounds.center;
    final ps = [for (final s in strokes) s.transformed(delta: delta)];
    final pe = [for (final e in elements) e.transformed(delta: delta)];
    final p = nb.pages[page];
    _commit(page, strokes: [...p.strokes, ...ps], elements: [...p.elements, ...pe]);
    _select(page, ps, pe);
  }

  // ---------- Entrada ----------

  /// Mantener Espacio desplaza el lienzo con cualquier herramienta (escritorio).
  bool get _spaceHeld => HardwareKeyboard.instance.logicalKeysPressed.contains(LogicalKeyboardKey.space);

  bool _isPanPointer(PointerDownEvent e) =>
      (e.kind == PointerDeviceKind.touch && !_fingerDraws) ||
      (e.kind != PointerDeviceKind.touch && _spaceHeld) ||
      (e.kind == PointerDeviceKind.mouse && e.buttons & (kMiddleMouseButton | kSecondaryMouseButton) != 0);

  bool _isEraserEvent(PointerEvent e) =>
      _tool == Tool.eraser ||
      e.kind == PointerDeviceKind.invertedStylus ||
      (e.kind == PointerDeviceKind.stylus && e.buttons & (kPrimaryStylusButton | kSecondaryStylusButton) != 0);

  /// El ratón reporta rango 0–1 en Linux pero siempre presión máxima: se simula.
  bool _hasPressure(PointerEvent e) => e.kind != PointerDeviceKind.mouse && e.pressureMax > e.pressureMin;

  double _pressure(PointerEvent e) {
    if (!_hasPressure(e)) return 0.5;
    final range = e.pressureMax - e.pressureMin;
    return range > 0 ? ((e.pressure - e.pressureMin) / range).clamp(0.0, 1.0) : 0.5;
  }

  void _onDown(PointerDownEvent e) {
    final inst = _instrument;
    if (inst != null &&
        _isPanPointer(e) &&
        _panPointers.isEmpty &&
        (_instrPointers.isNotEmpty || inst.contains(_toWorld(e.localPosition)))) {
      _instrPointers[e.pointer] = e.localPosition;
      return;
    }
    if (_isPanPointer(e)) {
      _panPointers[e.pointer] = e.localPosition;
      return;
    }
    if (_inkPointer != null) return;
    final pos = e.localPosition;
    _snapEdge = null;

    if (inst != null && !_isEraserEvent(e)) {
      final w = _toWorld(pos);
      if ((w - inst.handle).distance <= 16 / _scale) {
        _start(e, _InkMode.instrRotate);
        _rotateOffset = inst.angle - (w - inst.center).direction;
        return;
      }
      final inks = _tool == Tool.pen || _tool == Tool.highlighter || _tool == Tool.fadeInk;
      if (inks) _snapEdge = inst.edgeNear(w, 18 / _scale);
      if (_snapEdge == null && inst.contains(w)) {
        _start(e, _InkMode.instrMove);
        _dragStart = w;
        return;
      }
    }

    if (_isEraserEvent(e)) {
      _start(e, _InkMode.erase);
      _gestureBefore = {};
      _eraseAt(pos);
      return;
    }

    if (_tool == Tool.laser) {
      _start(e, _InkMode.laser);
      _addLaser(pos);
      return;
    }

    if (_tool == Tool.shape) {
      _onShapeDown(e, pos);
      return;
    }

    if (_tool == Tool.text) {
      final page = _pageAt(pos);
      if (page == null) return;
      _start(e, _InkMode.textTap);
      _livePage = page;
      _dragStart = _toPage(page, pos);
      return;
    }

    if (_tool == Tool.hand) {
      if (_startSelectionDrag(e, pos)) return;
      // Objeto bajo el puntero: seleccionarlo y moverlo. Si no hay nada, desplazar.
      final page = _pageAt(pos);
      if (page != null) {
        final p = _toPage(page, pos);
        final tol = 8 / _scale;
        final np = nb.pages[page];
        final stroke = np.strokes.where((s) => s.hitTest(p, tol)).lastOrNull;
        final el = stroke == null ? np.elements.where((x) => x.hitTest(p, tol)).lastOrNull : null;
        if (stroke != null || el != null) {
          _select(page, [?stroke], [?el]);
          _start(e, _InkMode.selMove);
          _dragStart = p;
          return;
        }
      }
      _clearSelection();
      _panPointers[e.pointer] = pos;
      return;
    }

    if (_tool == Tool.lasso) {
      if (_startSelectionDrag(e, pos)) return;
      final page = _pageAt(pos);
      if (page == null) return;
      _start(e, _InkMode.lasso);
      _livePage = page;
      _lasso = [_toPage(page, pos)];
      return;
    }

    assert(() {
      if (_loggedKinds.add(e.kind)) {
        debugPrint('Entrada: ${e.kind.name}, presión ${e.pressureMin}–${e.pressureMax}');
      }
      return true;
    }());
    final snapStart = _snapEdge == null ? pos : _toScreen(Instrument.project(_toWorld(pos), _snapEdge!));
    final page = _pageAt(snapStart);
    if (page == null) return;
    _clearSelection();
    _start(e, _InkMode.draw);
    _livePage = page;
    final isHl = _tool == Tool.highlighter;
    _live = Stroke(
      color: isHl ? _color.withValues(alpha: 0.35) : _color,
      size: isHl ? _size * 5 : _size * 2,
      kind: isHl ? StrokeKind.highlighter : StrokeKind.pen,
      hasPressure: _hasPressure(e),
    )..add(_inkPos(page, pos), _pressure(e));
    if (_tool == Tool.pen && _snapEdge == null) _armHold(pos);
    _overlay.value++;
  }

  /// Arrastre sobre la selección actual: manija = escalar, dentro = mover.
  /// Fuera de ella, la descarta y devuelve false.
  bool _startSelectionDrag(PointerDownEvent e, Offset pos) {
    if (_selPage == null) return false;
    final p = _toPage(_selPage!, pos);
    final r = _selRectNow;
    if ((p - r.bottomRight).distance <= 18 / _scale) {
      _start(e, _InkMode.selScale);
      return true;
    }
    if (r.inflate(6 / _scale).contains(p)) {
      _start(e, _InkMode.selMove);
      _dragStart = p;
      return true;
    }
    _clearSelection();
    return false;
  }

  void _start(PointerEvent e, _InkMode mode) {
    _inkPointer = e.pointer;
    _mode = mode;
  }

  void _onMove(PointerMoveEvent e) {
    if (_instrPointers.containsKey(e.pointer)) {
      _onInstrPointerMove(e.pointer, e.localPosition);
      return;
    }
    if (_panPointers.containsKey(e.pointer)) {
      _onPanPointerMove(e.pointer, e.localPosition);
      return;
    }
    if (e.pointer != _inkPointer) return;
    final pos = e.localPosition;
    switch (_mode!) {
      case _InkMode.draw:
        _live!.add(_inkPos(_livePage!, pos), _pressure(e));
        if (_snapEdge == null && (pos - _holdAnchor).distance > 4) _armHold(pos);
      case _InkMode.instrMove:
        final w = _toWorld(pos);
        _instrument!.center += w - _dragStart;
        _dragStart = w;
      case _InkMode.instrRotate:
        final inst = _instrument!;
        inst.angle = _snapAngle((_toWorld(pos) - inst.center).direction + _rotateOffset);
      case _InkMode.shapeCreate:
        _setActiveShape(_activeShape!.resizedFrom(_dragStart, _toPage(_shapePage!, pos)));
      case _InkMode.shapeHandle:
        _setActiveShape(_activeShape!.withPoint(_handle, _toPage(_shapePage!, pos)));
      case _InkMode.shapeMove:
        final p = _toPage(_shapePage!, pos);
        _setActiveShape(_activeShape!.transformed(delta: p - _dragStart));
        _dragStart = p;
      case _InkMode.laser:
        _addLaser(pos);
      case _InkMode.ignore:
      case _InkMode.textTap:
        break;
      case _InkMode.erase:
        _eraseAt(pos);
      case _InkMode.lasso:
        _lasso.add(_toPage(_livePage!, pos));
      case _InkMode.selMove:
        _selDelta = _toPage(_selPage!, pos) - _dragStart;
      case _InkMode.selScale:
        final v = _toPage(_selPage!, pos) - _selAnchor;
        final w = math.max(_selBounds.width, 1.0), h = math.max(_selBounds.height, 1.0);
        _selScale = math.max(v.dx / w, v.dy / h).clamp(0.1, 10.0);
    }
    _overlay.value++;
  }

  void _onUp(PointerEvent e) {
    if (_instrPointers.remove(e.pointer) != null) return;
    if (_panPointers.remove(e.pointer) != null) return;
    if (e.pointer != _inkPointer) return;
    final mode = _mode!;
    _inkPointer = null;
    _mode = null;
    _holdTimer?.cancel();
    switch (mode) {
      case _InkMode.draw:
        final s = _live!..finish();
        _live = null;
        final page = _livePage!;
        if (_tool == Tool.fadeInk) {
          _fading.add((page, s, _clock.elapsed));
          if (!_ticker.isActive) _ticker.start();
        } else {
          _commit(page, strokes: [...nb.pages[page].strokes, s]);
        }
      case _InkMode.laser:
      case _InkMode.instrMove:
      case _InkMode.instrRotate:
        break;
      case _InkMode.erase:
      case _InkMode.shapeCreate:
      case _InkMode.shapeHandle:
      case _InkMode.shapeMove:
      case _InkMode.ignore:
        final before = _gestureBefore;
        _gestureBefore = null;
        if (before != null &&
            before.entries.any(
              (e) =>
                  !identical(e.value.elements, nb.pages[e.key].elements) ||
                  !identical(e.value.strokes, nb.pages[e.key].strokes),
            )) {
          _pushHistory(before);
        }
      case _InkMode.textTap:
        final page = _livePage!;
        final p = _dragStart;
        final hit = nb.pages[page].elements.whereType<TextElement>().where((t) => t.hitTest(p, 4 / _scale)).lastOrNull;
        _editText(page, hit, p);
      case _InkMode.lasso:
        final page = _livePage!;
        final path = Path()..addPolygon(_lasso, true);
        _lasso = [];
        final p = nb.pages[page];
        _select(
          page,
          p.strokes.where((s) => s.insideLasso(path)).toList(),
          p.elements.where((e) => path.contains(e.bounds.center)).toList(),
        );
      case _InkMode.selMove:
      case _InkMode.selScale:
        if (_selDelta != Offset.zero || _selScale != 1) _applySelectionTransform();
    }
    _overlay.value++;
  }

  void _eraseAt(Offset screen) {
    final page = _pageAt(screen);
    if (page == null) return;
    final p = _toPage(page, screen);
    final np = nb.pages[page];
    final tol = 8 / _scale;
    final kept = np.strokes.where((s) => !s.hitTest(p, tol)).toList();
    // El borrador quita figuras, pero no textos ni imágenes (se borran con el lazo).
    final keptEls = np.elements.where((e) => e is! ShapeElement || !e.hitTest(p, tol)).toList();
    if (kept.length == np.strokes.length && keptEls.length == np.elements.length) return;
    _rememberBefore(page);
    np.content = (strokes: kept, elements: keptEls);
    if (_activeShape != null && !keptEls.contains(_activeShape)) _activeShape = null;
    _committed.value++;
  }

  // ---------- Instrumentos ----------

  Offset _toScreen(Offset world) => world * _scale + _pan;

  /// Posición de tinta en coordenadas de página; ajustada al borde del instrumento.
  Offset _inkPos(int page, Offset screen) =>
      _snapEdge == null ? _toPage(page, screen) : Instrument.project(_toWorld(screen), _snapEdge!) - _pageOrigin(page);

  /// Imanta a múltiplos de 15° cuando está a menos de 2°.
  static double _snapAngle(double a) {
    const step = math.pi / 12, tol = 2 * math.pi / 180;
    final nearest = (a / step).round() * step;
    return (a - nearest).abs() < tol ? nearest : a;
  }

  /// 1 dedo mueve el instrumento; 2 lo mueven y lo giran.
  void _onInstrPointerMove(int pointer, Offset pos) {
    final inst = _instrument;
    if (inst == null) return;
    final before = Map.of(_instrPointers);
    _instrPointers[pointer] = pos;
    Offset centroid(Iterable<Offset> ps) => ps.reduce((a, b) => a + b) / ps.length.toDouble();
    inst.center += (centroid(_instrPointers.values) - centroid(before.values)) / _scale;
    if (_instrPointers.length >= 2) {
      final keys = _instrPointers.keys.take(2).toList();
      final a0 = (before[keys[1]]! - before[keys[0]]!).direction;
      final a1 = (_instrPointers[keys[1]]! - _instrPointers[keys[0]]!).direction;
      inst.angle += a1 - a0;
    }
    _overlay.value++;
  }

  void _showInstrument(InstrumentType? type) => setState(() {
    _instrument = type == null ? null : Instrument(type, _toWorld(_viewSize.center(Offset.zero)));
    _instrPointers.clear();
    _overlay.value++;
  });

  // ---------- Presentación ----------

  void _addLaser(Offset screen) {
    _laser.add((screen, _clock.elapsed));
    if (!_ticker.isActive) _ticker.start();
  }

  void _onTick(Duration _) {
    final now = _clock.elapsed;
    _laser.removeWhere((p) => now - p.$2 > _laserLife);
    _fading.removeWhere((f) => now - f.$3 > _fadeDelay + _fadeLife);
    if (_laser.isEmpty && _fading.isEmpty) _ticker.stop();
    _overlay.value++;
  }

  void _onHover(PointerHoverEvent e) {
    if (_tool == Tool.laser && e.kind != PointerDeviceKind.touch) _addLaser(e.localPosition);
  }

  // ---------- Figuras ----------

  void _onShapeDown(PointerDownEvent e, Offset pos) {
    _clearSelection();
    if (_activeShape case final shape?) {
      final p = _toPage(_shapePage!, pos);
      for (var i = 0; i < shape.pts.length; i++) {
        if ((shape.pts[i] - p).distance <= 14 / _scale) {
          _beginShapeGesture(e, _InkMode.shapeHandle, _shapePage!);
          _handle = i;
          return;
        }
      }
    }
    final page = _pageAt(pos);
    if (page == null) return;
    final p = _toPage(page, pos);
    final hit = nb.pages[page].elements.whereType<ShapeElement>().where((s) => s.hitTest(p, 8 / _scale)).lastOrNull;
    _beginShapeGesture(e, hit == null ? _InkMode.shapeCreate : _InkMode.shapeMove, page);
    _dragStart = p;
    if (hit != null) {
      _activeShape = hit;
    } else {
      final shape = ShapeElement.create(_shapeType, p, p, _color, _size);
      _activeShape = shape;
      nb.pages[page].elements = [...nb.pages[page].elements, shape];
    }
    _committed.value++;
    setState(() {});
  }

  void _beginShapeGesture(PointerEvent e, _InkMode mode, int page) {
    _start(e, mode);
    _shapePage = page;
    _gestureBefore = {};
    _rememberBefore(page);
  }

  /// Sustituye la figura activa en su página (sin historial: lo cierra _onUp).
  void _setActiveShape(ShapeElement next) {
    final page = nb.pages[_shapePage!];
    final old = _activeShape!;
    page.elements = [for (final el in page.elements) identical(el, old) ? next : el];
    _activeShape = next;
    _committed.value++;
  }

  void _deactivateShape() {
    if (_activeShape == null) return;
    _activeShape = null;
    _overlay.value++;
    setState(() {});
  }

  /// Mantener el lápiz quieto ~0.6 s al final de un trazo lo convierte en figura.
  void _armHold(Offset pos) {
    _holdAnchor = pos;
    _holdTimer?.cancel();
    _holdTimer = Timer(const Duration(milliseconds: 600), _recognizeLive);
  }

  void _recognizeLive() {
    final live = _live;
    if (live == null || _mode != _InkMode.draw) return;
    final shape = recognizeShape(live.points, live.color, math.max(1.0, live.size * 0.6));
    if (shape == null) return;
    final page = _livePage!;
    _live = null;
    _shapePage = page;
    _gestureBefore = {};
    _rememberBefore(page);
    nb.pages[page].elements = [...nb.pages[page].elements, shape];
    _activeShape = shape;
    // Una línea reconocida sigue al lápiz por su extremo hasta soltar.
    if (shape.type == ShapeType.line) {
      _mode = _InkMode.shapeHandle;
      _handle = 1;
    } else {
      _mode = _InkMode.ignore;
    }
    _committed.value++;
    _overlay.value++;
    setState(() {});
  }

  /// 1 dedo: desplaza. 2+: desplaza y hace zoom alrededor del centroide.
  void _onPanPointerMove(int pointer, Offset pos) {
    Offset centroid(Iterable<Offset> ps) => ps.reduce((a, b) => a + b) / ps.length.toDouble();
    double spread(Iterable<Offset> ps, Offset c) => ps.map((p) => (p - c).distance).reduce((a, b) => a + b) / ps.length;

    final before = _panPointers.values.toList();
    _panPointers[pointer] = pos;
    final after = _panPointers.values.toList();
    final c0 = centroid(before), c1 = centroid(after);
    var factor = 1.0;
    if (after.length >= 2) {
      final s0 = spread(before, c0);
      if (s0 > 0) factor = spread(after, c1) / s0;
    }
    final world = _toWorld(c0);
    _scale = (_scale * factor).clamp(0.2, 6.0);
    _pan = c1 - world * _scale;
    _committed.value++;
  }

  void _onSignal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed) {
      _zoomAround(e.localPosition, math.exp(-e.scrollDelta.dy / 300));
    } else {
      _pan -= keys.isShiftPressed ? Offset(e.scrollDelta.dy, 0) : e.scrollDelta;
      _committed.value++;
    }
  }

  // ---------- Textos, stickers e imágenes ----------

  Future<void> _editText(int page, TextElement? existing, Offset at) async {
    final result = await showTextDialog(
      context,
      text: existing?.text ?? '',
      fontSize: existing?.fontSize ?? 18,
      color: existing?.color ?? _color,
    );
    if (result == null) return;
    final els = nb.pages[page].elements;
    if (existing == null) {
      if (result.text.trim().isEmpty) return;
      final t = TextElement(pos: at, text: result.text, fontSize: result.fontSize, color: _color);
      await RasterCache.instance.ensure(t);
      _commit(page, elements: [...els, t]);
    } else if (result.text.trim().isEmpty) {
      _commit(
        page,
        elements: [
          for (final e in els)
            if (!identical(e, existing)) e,
        ],
      );
    } else {
      final t = existing.copyWith(text: result.text, fontSize: result.fontSize);
      await RasterCache.instance.ensure(t);
      _commit(page, elements: [for (final e in els) identical(e, existing) ? t : e]);
    }
  }

  /// Añade un elemento centrado en la vista y lo deja seleccionado con el lazo.
  void _addCentered(PageElement Function(Offset center) make) {
    final page = _currentPage;
    final el = make(_toPage(page, _viewSize.center(Offset.zero)));
    _commit(page, elements: [...nb.pages[page].elements, el]);
    _setTool(Tool.lasso);
    _select(page, const [], [el]);
  }

  Future<void> _insertNote() async {
    final result = await showTextDialog(context, text: '', fontSize: 14, color: const Color(0xFF1F2328));
    if (result == null || result.text.trim().isEmpty) return;
    final t = TextElement(
      pos: Offset.zero,
      text: result.text,
      fontSize: result.fontSize,
      color: const Color(0xFF1F2328),
      note: true,
    );
    await RasterCache.instance.ensure(t);
    _addCentered((c) => t.transformed(delta: c - t.size.center(Offset.zero)));
  }

  /// Inserta una firma guardada (unos 50 mm de ancho) seleccionada para colocarla.
  Future<void> _insertSignature() async {
    final sig = await showSignatureSheet(context, _color);
    if (sig == null || sig.isEmpty || !mounted) return;
    final page = _currentPage;
    final b = strokesBounds(sig);
    final k = 50 * mm / b.width;
    final c = _toPage(page, _viewSize.center(Offset.zero));
    final placed = [for (final s in sig) s.transformed(scale: k, anchor: b.center, delta: c - b.center)];
    _commit(page, strokes: [...nb.pages[page].strokes, ...placed]);
    _setTool(Tool.lasso);
    _select(page, placed);
  }

  Future<void> _insertSticker() async {
    final sticker = await showStickerSheet(context);
    if (sticker == null) return;
    final t = TextElement(pos: Offset.zero, text: sticker, fontSize: 40, color: _color);
    await RasterCache.instance.ensure(t);
    _addCentered((c) => t.transformed(delta: c - t.size.center(Offset.zero)));
  }

  Future<void> _insertImage() async {
    try {
      final f = await FilePicker.pickFile(type: FileType.image);
      if (f == null) return;
      final bytes = await f.xFile.readAsBytes();
      final img = (await (await ui.instantiateImageCodec(bytes)).getNextFrame()).image;
      final maxW = nb.infinite ? 400.0 : nb.pages[_currentPage].size.width * 0.6;
      final w = math.min(maxW, img.width.toDouble());
      final h = w * img.height / img.width;
      img.dispose();
      _addCentered(
        (c) => ImageElement(
          id: ImageElement.newId(),
          bytes: bytes,
          rect: Rect.fromCenter(center: c, width: w, height: h),
        ),
      );
    } catch (e) {
      if (mounted) _snack('No se pudo insertar la imagen: $e');
    }
  }

  void _clearPage() {
    final page = _currentPage;
    final np = nb.pages[page];
    if (np.strokes.isEmpty && np.elements.isEmpty) return;
    _clearSelection();
    _activeShape = null;
    _commit(page, strokes: [], elements: []);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(nb.infinite ? 'Lienzo borrado' : 'Página ${page + 1} borrada'),
        action: SnackBarAction(label: 'Deshacer', onPressed: _undoAction),
      ),
    );
  }

  // ---------- Páginas y menú ----------

  void _addPage() {
    final i = _currentPage;
    // Tras una página de PDF: página en blanco del mismo tamaño.
    final prev = nb.pages[i];
    nb.pages.insert(i + 1, NotePage(style: prev.style, customSize: prev.customSize));
    _afterPagesChanged();
    _pan = Offset(_pan.dx, 88 - _pageRects[i + 1].top * _scale);
    _committed.value++;
  }

  Future<void> _deletePage() async {
    if (nb.pages.length <= 1) return;
    final i = _currentPage;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('¿Eliminar la página ${i + 1}?'),
        content: const Text('No se puede deshacer.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Eliminar')),
        ],
      ),
    );
    if (ok != true) return;
    nb.pages.removeAt(i);
    _afterPagesChanged();
  }

  /// Añadir/quitar páginas cambia los índices: el historial deja de ser válido.
  void _afterPagesChanged() {
    _clearSelection();
    _undo.clear();
    _redo.clear();
    _layoutPages();
    _contentChanged();
  }

  Future<void> _editPaper() async {
    final i = _currentPage;
    await showPaperSheet(
      context,
      initial: nb.pages[i].style,
      infinite: nb.infinite,
      onChanged: (style, allPages) {
        for (var k = 0; k < nb.pages.length; k++) {
          if (allPages || k == i) nb.pages[k].style = style;
        }
        _layoutPages();
        _contentChanged();
      },
    );
  }

  Future<void> _export({required bool pdf}) async {
    await _saveNow();
    final title = Library.titleOf(widget.file);
    try {
      final bytes = pdf ? await exportPdf(nb) : await renderPagePng(nb, _currentPage);
      final uri = await FilePicker.saveFile(
        fileName: pdf ? '$title.pdf' : '$title - página ${_currentPage + 1}.png',
        bytes: bytes,
        mimeType: pdf ? 'application/pdf' : 'image/png',
      );
      if (uri != null && mounted) _snack('Exportado');
    } catch (e) {
      if (mounted) _snack('No se pudo exportar: $e');
    }
  }

  // ---------- Tableta gráfica ----------

  void _setTabletMode(TabletMapMode m, {bool persist = true}) {
    setState(() => _tabletMode = m);
    if (persist) TabletMapper.instance.saveMode(m);
    _tabletPoll?.cancel();
    if (m == TabletMapMode.off) {
      _tabletRegion = null;
      _overlay.value++;
      TabletMapper.instance.restore();
      return;
    }
    // Sondeo lento para seguir movimientos/redimensiones de la ventana.
    _tabletPoll = Timer.periodic(const Duration(seconds: 1), (_) => _updateTablet());
    _updateTablet();
  }

  void _scheduleTabletUpdate() {
    _tabletDebounce?.cancel();
    _tabletDebounce = Timer(const Duration(milliseconds: 200), _updateTablet);
  }

  Future<void> _updateTablet() async {
    if (_tabletMode == TabletMapMode.off || _viewSize.isEmpty) return;
    // No mover el área a mitad de un trazo.
    if (_inkPointer != null) return _scheduleTabletUpdate();
    final mapper = TabletMapper.instance;
    try {
      final win = await mapper.windowRect();
      if (win == null || !mounted || _tabletMode == TabletMapMode.off) return;
      final view = Offset.zero & _viewSize;
      var target = view;
      if (_tabletMode == TabletMapMode.page && !nb.infinite) {
        final r = _pageRects[_currentPage];
        target = Rect.fromLTRB(
          r.left * _scale + _pan.dx,
          r.top * _scale + _pan.dy,
          r.right * _scale + _pan.dx,
          r.bottom * _scale + _pan.dy,
        ).intersect(view);
        if (target.isEmpty) target = view;
      }
      final region = containAspect(target, await mapper.aspect());
      // Hyprland y Flutter pueden usar escalas distintas; sin barra de título
      // la vista ocupa toda la ventana y basta un factor.
      final k = win.width / _viewSize.width;
      final top = win.height - _viewSize.height * k;
      await mapper.apply(
        Rect.fromLTWH(win.left + region.left * k, win.top + top + region.top * k, region.width * k, region.height * k),
      );
      if (region != _tabletRegion) {
        _tabletRegion = region;
        _overlay.value++;
      }
    } catch (e) {
      _tabletPoll?.cancel();
      if (mounted) _snack('No se pudo ajustar la tableta: $e');
    }
  }

  // ---------- UI ----------

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = nb.infinite ? nb.pages.first.style.background : (dark ? const Color(0xFF2A2C30) : const Color(0xFFE9E9E4));
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = Navigator.of(context);
        await _saveNow();
        nav.pop();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyZ, control: true): _undoAction,
          const SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true): _redoAction,
          const SingleActivator(LogicalKeyboardKey.keyY, control: true): _redoAction,
          const SingleActivator(LogicalKeyboardKey.keyC, control: true): _copySelection,
          const SingleActivator(LogicalKeyboardKey.keyV, control: true): _paste,
          const SingleActivator(LogicalKeyboardKey.delete): _deleteSelection,
          const SingleActivator(LogicalKeyboardKey.backspace): _deleteSelection,
          const SingleActivator(LogicalKeyboardKey.escape): _clearSelection,
          const SingleActivator(LogicalKeyboardKey.keyP): () => _setTool(Tool.pen),
          const SingleActivator(LogicalKeyboardKey.keyH): () => _setTool(Tool.highlighter),
          const SingleActivator(LogicalKeyboardKey.keyE): () => _setTool(Tool.eraser),
          const SingleActivator(LogicalKeyboardKey.keyV): () => _setTool(Tool.hand),
          const SingleActivator(LogicalKeyboardKey.keyL): () => _setTool(Tool.lasso),
          const SingleActivator(LogicalKeyboardKey.keyF): () => _setTool(Tool.shape),
          const SingleActivator(LogicalKeyboardKey.keyT): () => _setTool(Tool.text),
          const SingleActivator(LogicalKeyboardKey.keyK): () => _setTool(Tool.laser),
          const SingleActivator(LogicalKeyboardKey.keyG): () => _setTool(Tool.fadeInk),
          const SingleActivator(LogicalKeyboardKey.f5): _togglePresenting,
          const SingleActivator(LogicalKeyboardKey.keyR): () =>
              _showInstrument(_instrument == null ? InstrumentType.ruler : null),
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: bg,
            body: LayoutBuilder(
              builder: (context, constraints) {
                _dpr = MediaQuery.devicePixelRatioOf(context);
                _fitIfNeeded(constraints.biggest);
                _viewSize = constraints.biggest;
                return Stack(
                  children: [
                    Positioned.fill(
                      child: MouseRegion(
                        cursor: _tool == Tool.hand ? SystemMouseCursors.grab : SystemMouseCursors.precise,
                        child: Listener(
                          behavior: HitTestBehavior.opaque,
                          onPointerDown: _onDown,
                          onPointerMove: _onMove,
                          onPointerUp: _onUp,
                          onPointerCancel: _onUp,
                          onPointerSignal: _onSignal,
                          onPointerHover: _onHover,
                          onPointerPanZoomStart: (_) => _lastPanZoomScale = 1,
                          onPointerPanZoomUpdate: (e) {
                            _pan += e.panDelta;
                            _zoomAround(e.localPosition, e.scale / _lastPanZoomScale);
                            _lastPanZoomScale = e.scale;
                          },
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              RepaintBoundary(child: CustomPaint(painter: _PagesPainter(this))),
                              RepaintBoundary(child: CustomPaint(painter: _OverlayPainter(this))),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (_presenting)
                      Positioned(right: 16, bottom: 16, child: _presentationBar())
                    else
                      Positioned(top: 12, left: 12, right: 12, child: Center(child: _toolbar())),
                    if (_selPage != null && _mode == null) _selectionBar(),
                    if (!nb.infinite && nb.pages.length > 1 && !_presenting)
                      Positioned(left: 12, bottom: 12, child: _pageIndicator()),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _toolbar() {
    final scheme = Theme.of(context).colorScheme;
    Widget toolBtn(Tool t, IconData icon, String tip) =>
        IconButton(tooltip: tip, isSelected: _tool == t, icon: Icon(icon), onPressed: () => _setTool(t));
    return Material(
      elevation: 3,
      borderRadius: BorderRadius.circular(28),
      color: scheme.surface,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              tooltip: 'Biblioteca',
              icon: const Icon(Icons.arrow_back),
              onPressed: () => Navigator.maybePop(context),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(
                  Library.titleOf(widget.file),
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            ),
            toolBtn(Tool.pen, Icons.edit, 'Pluma (P)'),
            toolBtn(Tool.highlighter, Icons.highlight, 'Resaltador (H)'),
            toolBtn(Tool.hand, Icons.pan_tool_outlined, 'Mover (V) · Espacio para desplazar'),
            _eraserButton(scheme),
            toolBtn(Tool.lasso, Icons.gesture, 'Lazo (L)'),
            toolBtn(Tool.text, Icons.title, 'Texto y fórmulas (T)'),
            PopupMenuButton<String>(
              tooltip: 'Instrumentos (R)',
              icon: Icon(Icons.straighten, color: _instrument != null ? scheme.primary : null),
              onSelected: (v) => _showInstrument(InstrumentType.values.asNameMap()[v]),
              itemBuilder: (_) => [
                for (final t in InstrumentType.values)
                  CheckedPopupMenuItem(value: t.name, checked: _instrument?.type == t, child: Text(t.label)),
                if (_instrument != null) const PopupMenuItem(value: 'none', child: Text('Ocultar')),
              ],
            ),
            toolBtn(Tool.laser, Icons.highlight_alt, 'Puntero láser (K)'),
            toolBtn(Tool.fadeInk, Icons.auto_awesome, 'Tinta temporal (G)'),
            PopupMenuButton<ShapeType>(
              tooltip: 'Figuras (F)',
              icon: Icon(_shapeIcon(_shapeType), color: _tool == Tool.shape ? scheme.primary : null),
              onSelected: (t) {
                _shapeType = t;
                _setTool(Tool.shape);
              },
              itemBuilder: (_) => [
                for (final t in ShapeType.values)
                  PopupMenuItem(
                    value: t,
                    child: ListTile(leading: Icon(_shapeIcon(t)), title: Text(t.label)),
                  ),
              ],
            ),
            const SizedBox(width: 6),
            for (final c in _colors) _swatch(c, _color == c, () => _setPen(color: c)),
            const SizedBox(width: 6),
            for (final s in _sizes)
              IconButton(
                tooltip: 'Grosor',
                isSelected: _size == s,
                icon: Icon(Icons.circle, size: 6 + s * 2),
                onPressed: () => _setPen(size: s),
              ),
            const SizedBox(width: 6),
            IconButton(
              tooltip: 'Deshacer',
              icon: const Icon(Icons.undo),
              onPressed: _undo.isEmpty ? null : _undoAction,
            ),
            IconButton(tooltip: 'Rehacer', icon: const Icon(Icons.redo), onPressed: _redo.isEmpty ? null : _redoAction),
            IconButton(
              tooltip: 'Modo presentación',
              icon: const Icon(Icons.co_present_outlined),
              onPressed: _togglePresenting,
            ),
            if (_clipboard.strokes.isNotEmpty || _clipboard.elements.isNotEmpty)
              IconButton(tooltip: 'Pegar', icon: const Icon(Icons.content_paste), onPressed: _paste),
            PopupMenuButton<String>(
              tooltip: 'Más',
              icon: const Icon(Icons.more_vert),
              onSelected: (v) => switch (v) {
                'paper' => _editPaper(),
                'add' => _addPage(),
                'delete' => _deletePage(),
                'pdf' => _export(pdf: true),
                'png' => _export(pdf: false),
                'image' => _insertImage(),
                'sticker' => _insertSticker(),
                'note' => _insertNote(),
                'sign' => _insertSignature(),
                'finger' => setState(() => _fingerDraws = !_fingerDraws),
                final t when t.startsWith('tablet:') => _setTabletMode(TabletMapMode.values.byName(t.substring(7))),
                _ => null,
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'paper',
                  child: ListTile(leading: Icon(Icons.grid_on), title: Text('Papel…')),
                ),
                if (!nb.infinite) ...[
                  const PopupMenuItem(
                    value: 'add',
                    child: ListTile(leading: Icon(Icons.note_add_outlined), title: Text('Añadir página')),
                  ),
                  if (nb.pages.length > 1)
                    const PopupMenuItem(
                      value: 'delete',
                      child: ListTile(leading: Icon(Icons.delete_outline), title: Text('Eliminar página')),
                    ),
                ],
                const PopupMenuItem(
                  value: 'image',
                  child: ListTile(leading: Icon(Icons.add_photo_alternate_outlined), title: Text('Insertar imagen')),
                ),
                const PopupMenuItem(
                  value: 'sticker',
                  child: ListTile(leading: Icon(Icons.emoji_emotions_outlined), title: Text('Insertar sticker')),
                ),
                const PopupMenuItem(
                  value: 'note',
                  child: ListTile(leading: Icon(Icons.sticky_note_2_outlined), title: Text('Nota adhesiva')),
                ),
                const PopupMenuItem(
                  value: 'sign',
                  child: ListTile(leading: Icon(Icons.draw_outlined), title: Text('Firmar…')),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem(
                  value: 'pdf',
                  child: ListTile(leading: Icon(Icons.picture_as_pdf_outlined), title: Text('Exportar PDF')),
                ),
                PopupMenuItem(
                  value: 'png',
                  child: ListTile(
                    leading: const Icon(Icons.image_outlined),
                    title: Text(nb.infinite ? 'Exportar PNG' : 'Exportar página como PNG'),
                  ),
                ),
                CheckedPopupMenuItem(value: 'finger', checked: _fingerDraws, child: const Text('Dibujar con el dedo')),
                if (TabletMapper.supported) ...[
                  const PopupMenuDivider(),
                  const PopupMenuItem(enabled: false, height: 32, child: Text('Tableta gráfica')),
                  for (final m in TabletMapMode.values)
                    CheckedPopupMenuItem(value: 'tablet:${m.name}', checked: _tabletMode == m, child: Text(m.label)),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Borrador: elegir la herramienta o borrar toda la página.
  Widget _eraserButton(ColorScheme scheme) => PopupMenuButton<String>(
    tooltip: 'Borrador (E)',
    icon: Icon(Icons.auto_fix_normal, color: _tool == Tool.eraser ? scheme.primary : null),
    onSelected: (v) => v == 'all' ? _clearPage() : _setTool(Tool.eraser),
    itemBuilder: (_) => [
      const PopupMenuItem(
        value: 'tool',
        child: ListTile(leading: Icon(Icons.auto_fix_normal), title: Text('Borrar trazos que toco')),
      ),
      PopupMenuItem(
        value: 'all',
        child: ListTile(
          leading: const Icon(Icons.delete_sweep_outlined),
          title: Text(nb.infinite ? 'Borrar todo el lienzo' : 'Borrar toda la página'),
        ),
      ),
    ],
  );

  // Color y grosor se recuerdan entre sesiones.
  static const _colorKey = 'penColor', _sizeKey = 'penSize';

  Future<void> _loadPenPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final c = prefs.getInt(_colorKey), sz = prefs.getDouble(_sizeKey);
    if (!mounted) return;
    setState(() {
      if (c != null && _colors.any((x) => x.toARGB32() == c)) _color = Color(c);
      if (sz != null && _sizes.contains(sz)) _size = sz;
    });
  }

  void _setPen({Color? color, double? size}) {
    setState(() {
      _color = color ?? _color;
      _size = size ?? _size;
    });
    SharedPreferences.getInstance().then((p) {
      p.setInt(_colorKey, _color.toARGB32());
      p.setDouble(_sizeKey, _size);
    });
  }

  /// "3 / 12": toca para saltar a una página.
  Widget _pageIndicator() {
    return ValueListenableBuilder(
      valueListenable: _committed,
      builder: (context, _, _) => Material(
        elevation: 2,
        borderRadius: BorderRadius.circular(16),
        color: Theme.of(context).colorScheme.surface,
        child: PopupMenuButton<int>(
          tooltip: 'Ir a página',
          onSelected: _goToPage,
          itemBuilder: (_) => [for (var i = 0; i < nb.pages.length; i++) PopupMenuItem(value: i, child: Text('Página ${i + 1}'))],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text('${_currentPage + 1} / ${nb.pages.length}'),
          ),
        ),
      ),
    );
  }

  void _goToPage(int i) {
    _pan = Offset(_pan.dx, 88 - _pageRects[i].top * _scale);
    _committed.value++;
  }

  void _togglePresenting() => setState(() {
    _presenting = !_presenting;
    _clearSelection();
  });

  /// Barra mínima del modo presentación (abajo a la derecha).
  Widget _presentationBar() {
    Widget tool(Tool t, IconData icon, String tip) =>
        IconButton(tooltip: tip, isSelected: _tool == t, icon: Icon(icon), onPressed: () => _setTool(t));
    return Material(
      elevation: 3,
      borderRadius: BorderRadius.circular(28),
      color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.92),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          tool(Tool.pen, Icons.edit, 'Pluma'),
          tool(Tool.highlighter, Icons.highlight, 'Resaltador'),
          tool(Tool.laser, Icons.highlight_alt, 'Puntero láser'),
          tool(Tool.fadeInk, Icons.auto_awesome, 'Tinta temporal'),
          tool(Tool.hand, Icons.pan_tool_outlined, 'Mover'),
          _eraserButton(Theme.of(context).colorScheme),
          for (final c in _colors.take(4)) _swatch(c, _color == c, () => _setPen(color: c)),
          IconButton(tooltip: 'Deshacer', icon: const Icon(Icons.undo), onPressed: _undo.isEmpty ? null : _undoAction),
          IconButton(
            tooltip: 'Salir de presentación (F5)',
            icon: const Icon(Icons.close_fullscreen),
            onPressed: _togglePresenting,
          ),
        ],
      ),
    );
  }

  void _setTool(Tool t) => setState(() {
    _tool = t;
    if (t != Tool.lasso && t != Tool.hand) _clearSelection();
    if (t != Tool.shape) _deactivateShape();
  });

  static IconData _shapeIcon(ShapeType t) => switch (t) {
    ShapeType.line => Icons.horizontal_rule,
    ShapeType.arrow => Icons.arrow_right_alt,
    ShapeType.rect => Icons.crop_square,
    ShapeType.ellipse => Icons.egg_outlined,
    ShapeType.circle => Icons.circle_outlined,
    ShapeType.triangle => Icons.change_history,
    ShapeType.axes => Icons.add,
  };

  Widget _swatch(Color c, bool selected, VoidCallback onTap) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 22,
        height: 22,
        margin: const EdgeInsets.symmetric(horizontal: 3),
        decoration: BoxDecoration(
          color: c,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? scheme.primary : Colors.black26,
            width: selected ? 3 : 1,
            strokeAlign: BorderSide.strokeAlignOutside,
          ),
        ),
      ),
    );
  }

  Widget _selectionBar() {
    final r = _selRectNow;
    final topLeft = (r.topLeft + _pageOrigin(_selPage!)) * _scale + _pan;
    return Positioned(
      left: topLeft.dx.clamp(8.0, math.max(8.0, _viewSize.width - 340)),
      top: (topLeft.dy - 56).clamp(72.0, math.max(72.0, _viewSize.height - 56)),
      child: Material(
        elevation: 3,
        borderRadius: BorderRadius.circular(24),
        color: Theme.of(context).colorScheme.surface,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(width: 6),
            for (final c in _colors) _swatch(c, false, () => _recolorSelection(c)),
            IconButton(tooltip: 'Copiar', icon: const Icon(Icons.copy), onPressed: _copySelection),
            IconButton(tooltip: 'Eliminar', icon: const Icon(Icons.delete_outline), onPressed: _deleteSelection),
          ],
        ),
      ),
    );
  }
}

class _PagesPainter extends CustomPainter {
  _PagesPainter(this.s) : super(repaint: s._committed);
  final _EditorScreenState s;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(s._pan.dx, s._pan.dy);
    canvas.scale(s._scale);
    final visible = Rect.fromLTWH(
      -s._pan.dx / s._scale,
      -s._pan.dy / s._scale,
      size.width / s._scale,
      size.height / s._scale,
    );
    final hidden = <Object>{...s._sel, ...s._selEls};

    if (s.nb.infinite) {
      final page = s.nb.pages.first;
      paintPattern(canvas, page.style.pattern, page.style.dark, visible, Offset.zero);
      canvas.drawPicture(
        _picture(0, hidden, () {
          final rec = ui.PictureRecorder();
          paintContent(Canvas(rec), page, hidden: hidden);
          return rec.endRecording();
        }),
      );
      return;
    }

    final shadow = Paint()
      ..color = const Color(0x22000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    for (var i = 0; i < s._pageRects.length; i++) {
      final r = s._pageRects[i];
      if (!r.overlaps(visible)) continue;
      canvas.drawRect(r.shift(const Offset(0, 2)), shadow);
      canvas.save();
      canvas.translate(r.left, r.top);
      final page = s.nb.pages[i];
      final bg = page.pdf == null ? null : RasterCache.instance.pdfPage(s.nb, page.pdf!, s._scale * s._dpr);
      canvas.drawPicture(
        _picture(i, hidden, () {
          final rec = ui.PictureRecorder();
          paintPage(Canvas(rec), page, hidden: hidden, background: bg);
          return rec.endRecording();
        }),
      );
      canvas.restore();
    }
  }

  /// Picture cacheada por página; se regenera si cambian trazos, papel o selección.
  ui.Picture _picture(int i, Set<Object> hidden, ui.Picture Function() build) {
    final page = s.nb.pages[i];
    final hiddenKey = s._selPage == i ? s._selKey : const Object();
    final cached = s._pictureCache[page];
    if (cached != null &&
        identical(cached.$1, page.strokes) &&
        identical(cached.$2, page.elements) &&
        identical(cached.$3, page.style) &&
        identical(cached.$4, hiddenKey)) {
      return cached.$5;
    }
    cached?.$5.dispose();
    final pic = build();
    s._pictureCache[page] = (page.strokes, page.elements, page.style, hiddenKey, pic);
    return pic;
  }

  @override
  bool shouldRepaint(_PagesPainter old) => true;
}

class _OverlayPainter extends CustomPainter {
  _OverlayPainter(this.s) : super(repaint: Listenable.merge([s._committed, s._overlay]));
  final _EditorScreenState s;

  @override
  void paint(Canvas canvas, Size size) {
    if (s._tabletRegion case final r?) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(r.deflate(1), const Radius.circular(6)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = const Color(0x592F6FEB),
      );
    }
    final now = s._clock.elapsed;
    for (var i = 1; i < s._laser.length; i++) {
      final (a, ta) = s._laser[i - 1];
      final (b, _) = s._laser[i];
      final life = 1 - (now - ta).inMicroseconds / _EditorScreenState._laserLife.inMicroseconds;
      if (life <= 0 || (b - a).distance > 120) continue;
      canvas.drawLine(
        a,
        b,
        Paint()
          ..color = Color.fromRGBO(255, 40, 40, 0.35 * life)
          ..strokeWidth = 14 * life + 2
          ..strokeCap = StrokeCap.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
      canvas.drawLine(
        a,
        b,
        Paint()
          ..color = Color.fromRGBO(255, 60, 60, life)
          ..strokeWidth = 4 * life + 1
          ..strokeCap = StrokeCap.round,
      );
    }

    canvas.translate(s._pan.dx, s._pan.dy);
    canvas.scale(s._scale);

    for (final (page, st, t) in s._fading) {
      final age = now - t - _EditorScreenState._fadeDelay;
      final alpha = age.isNegative ? 1.0 : 1 - age.inMicroseconds / _EditorScreenState._fadeLife.inMicroseconds;
      if (alpha <= 0) continue;
      final o = s._pageOrigin(page);
      canvas.save();
      canvas.translate(o.dx, o.dy);
      canvas.drawPath(st.path, Paint()..color = st.color.withValues(alpha: st.color.a * alpha));
      canvas.restore();
    }

    if (s._live case final live?) {
      final page = s._livePage!;
      canvas.save();
      canvas.translate(s._pageOrigin(page).dx, s._pageOrigin(page).dy);
      if (!s.nb.infinite) canvas.clipRect(Offset.zero & s.nb.pages[page].size);
      paintStroke(canvas, live);
      canvas.restore();
    }

    if (s._lasso.length > 1) {
      final o = s._pageOrigin(s._livePage!);
      final path = Path()..addPolygon([for (final p in s._lasso) p + o], false);
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5 / s._scale
          ..color = const Color(0xFF2F6FEB),
      );
    }

    if (s._selPage case final page?) {
      final o = s._pageOrigin(page);
      canvas.save();
      canvas.translate(o.dx, o.dy);
      canvas.save();
      final a = s._selAnchor;
      canvas.translate(a.dx + s._selDelta.dx, a.dy + s._selDelta.dy);
      canvas.scale(s._selScale);
      canvas.translate(-a.dx, -a.dy);
      for (final el in s._selEls) {
        paintElement(canvas, el);
      }
      for (final st in s._sel) {
        paintStroke(canvas, st);
      }
      canvas.restore();
      final r = s._selRectNow;
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2 / s._scale
        ..color = const Color(0xFF2F6FEB);
      canvas.drawRect(r, line);
      canvas.drawCircle(r.bottomRight, 7 / s._scale, Paint()..color = const Color(0xFF2F6FEB));
      canvas.drawCircle(r.bottomRight, 4 / s._scale, Paint()..color = Colors.white);
      canvas.restore();
    }

    s._instrument?.paint(canvas, s._scale, dark: s.nb.pages[s._currentPage].style.dark);

    if ((s._activeShape, s._shapePage) case (final shape?, final page?) when s._tool == Tool.shape) {
      final o = s._pageOrigin(page);
      for (final pt in shape.pts) {
        canvas.drawCircle(pt + o, 6 / s._scale, Paint()..color = const Color(0xFF2F6FEB));
        canvas.drawCircle(pt + o, 3.5 / s._scale, Paint()..color = Colors.white);
      }
    }
  }

  @override
  bool shouldRepaint(_OverlayPainter old) => true;
}
