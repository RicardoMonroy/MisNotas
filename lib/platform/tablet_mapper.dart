import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:shared_preferences/shared_preferences.dart';

enum TabletMapMode {
  off('Pantalla completa (sistema)'),
  window('Ajustar a la ventana'),
  page('Ajustar a la página');

  const TabletMapMode(this.label);
  final String label;
}

/// Mapea el área de la tableta gráfica a un rectángulo de pantalla en Hyprland,
/// cambiando `input:tablet:region_*` en vivo. Guarda los valores originales
/// (también en disco, por si la app se cierra de golpe) y los restaura.
class TabletMapper {
  TabletMapper._();
  static final instance = TabletMapper._();

  static const _modeKey = 'tabletMode';
  static const _originalKey = 'tabletOriginal';

  static bool get supported =>
      Platform.isLinux && Platform.environment.containsKey('HYPRLAND_INSTANCE_SIGNATURE');

  Map<String, dynamic>? _original;
  Rect? _applied;
  double? _aspect;

  Future<TabletMapMode> loadMode() async {
    final prefs = await SharedPreferences.getInstance();
    return TabletMapMode.values.asNameMap()[prefs.getString(_modeKey)] ?? TabletMapMode.off;
  }

  Future<void> saveMode(TabletMapMode m) async =>
      (await SharedPreferences.getInstance()).setString(_modeKey, m.name);

  /// Si la app murió con la tableta mapeada, deja todo como estaba.
  Future<void> recoverFromCrash() async {
    if (!supported) return;
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_originalKey);
    if (saved == null) return;
    _original = jsonDecode(saved) as Map<String, dynamic>;
    await restore();
  }

  /// Proporción ancho/alto del área activa de la tableta (S640: 1.6).
  Future<double> aspect() async {
    if (_aspect != null) return _aspect!;
    final out = await _hyprctl(['devices']);
    final m = RegExp(r'size:\s*([\d.]+)x([\d.]+)mm').firstMatch(out);
    _aspect = m == null ? 1.6 : double.parse(m[1]!) / double.parse(m[2]!);
    return _aspect!;
  }

  /// Posición y tamaño de nuestra ventana en coordenadas globales de Hyprland.
  Future<Rect?> windowRect() async {
    final clients = jsonDecode(await _hyprctl(['clients', '-j'])) as List;
    for (final c in clients.cast<Map<String, dynamic>>()) {
      if (c['pid'] == pid) {
        final at = (c['at'] as List).cast<num>(), size = (c['size'] as List).cast<num>();
        return Rect.fromLTWH(at[0].toDouble(), at[1].toDouble(), size[0].toDouble(), size[1].toDouble());
      }
    }
    return null;
  }

  Future<void> apply(Rect region) async {
    final r = Rect.fromLTRB(
      region.left.roundToDouble(),
      region.top.roundToDouble(),
      region.right.roundToDouble(),
      region.bottom.roundToDouble(),
    );
    if (r == _applied || r.width < 10 || r.height < 10) return;
    if (_original == null) {
      _original = {
        'position': await _getOption('region_position', 'vec2'),
        'size': await _getOption('region_size', 'vec2'),
        'absolute': await _getOption('absolute_region_position', 'bool'),
        'output': await _getOption('output', 'str'),
      };
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_originalKey, jsonEncode(_original));
    }
    final clearOutput = _original!['output'] != '[[EMPTY]]';
    await _set({
      if (clearOutput) 'output': '""',
      'absolute_region_position': 'true',
      'region_position': '"${r.left.toInt()} ${r.top.toInt()}"',
      'region_size': '"${r.width.toInt()} ${r.height.toInt()}"',
    });
    _applied = r;
  }

  Future<void> restore() async {
    final o = _original;
    if (o == null) return;
    String vec(dynamic v) => '"${(v as List).join(' ')}"';
    await _set({
      'region_position': vec(o['position']),
      'region_size': vec(o['size']),
      'absolute_region_position': '${o['absolute']}',
      if (o['output'] != '[[EMPTY]]') 'output': jsonEncode(o['output']),
    });
    _original = null;
    _applied = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_originalKey);
  }

  Future<dynamic> _getOption(String name, String type) async {
    final j = jsonDecode(await _hyprctl(['getoption', 'input:tablet:$name', '-j'])) as Map<String, dynamic>;
    return j[type];
  }

  /// Hyprland ≥ 0.55 usa configuración Lua (`eval`); antes, `keyword`.
  Future<void> _set(Map<String, String> luaValues) async {
    final fields = luaValues.entries.map((e) => '${e.key} = ${e.value}').join(', ');
    final out = await _hyprctl(['eval', 'hl.config({ input = { tablet = { $fields } } })']);
    if (out.trim() == 'ok') return;
    final batch = luaValues.entries
        .map((e) => 'keyword input:tablet:${e.key} ${e.value.replaceAll('"', '')}')
        .join('; ');
    await _hyprctl(['--batch', batch]);
  }

  static Future<String> _hyprctl(List<String> args) async {
    final r = await Process.run('hyprctl', args);
    return r.stdout as String;
  }
}

/// Rectángulo más grande con proporción [aspect] centrado dentro de [target]:
/// toda el área de la tableta cabe sin deformarse.
Rect containAspect(Rect target, double aspect) {
  if (target.width / target.height > aspect) {
    final w = target.height * aspect;
    return Rect.fromLTWH(target.center.dx - w / 2, target.top, w, target.height);
  }
  final h = target.width / aspect;
  return Rect.fromLTWH(target.left, target.center.dy - h / 2, target.width, h);
}
