import 'package:flutter/material.dart';

import '../model/paper.dart';

/// Panel inferior para elegir tamaño, patrón, fondo y márgenes.
/// Aplica cada cambio en vivo vía [onChanged].
Future<void> showPaperSheet(
  BuildContext context, {
  required PaperStyle initial,
  required bool infinite,
  required void Function(PaperStyle style, bool allPages) onChanged,
}) {
  var style = initial;
  var allPages = false;
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setSheet) {
        void update(PaperStyle s) {
          setSheet(() => style = s);
          onChanged(style, allPages);
        }

        Widget section(String title, List<Widget> chips) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.labelLarge),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, runSpacing: 4, children: chips),
                ],
              ),
            );

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                section('Patrón', [
                  for (final p in PaperPattern.values)
                    ChoiceChip(
                      label: Text(p.label),
                      selected: style.pattern == p,
                      onSelected: (_) => update(style.copyWith(pattern: p)),
                    ),
                ]),
                section('Fondo', [
                  ChoiceChip(label: const Text('Claro'), selected: !style.dark, onSelected: (_) => update(style.copyWith(dark: false))),
                  ChoiceChip(label: const Text('Pizarra oscura'), selected: style.dark, onSelected: (_) => update(style.copyWith(dark: true))),
                ]),
                if (!infinite) ...[
                  section('Tamaño', [
                    for (final f in PageFormat.all)
                      ChoiceChip(
                        label: Text(f.label),
                        selected: style.format == f.key,
                        onSelected: (_) => update(style.copyWith(format: f.key)),
                      ),
                  ]),
                  section('Orientación', [
                    ChoiceChip(label: const Text('Vertical'), selected: !style.landscape, onSelected: (_) => update(style.copyWith(landscape: false))),
                    ChoiceChip(label: const Text('Horizontal'), selected: style.landscape, onSelected: (_) => update(style.copyWith(landscape: true))),
                  ]),
                  section('Márgenes', [
                    for (final m in PaperStyle.margins)
                      ChoiceChip(
                        label: Text(m == 0 ? 'Sin margen' : '${m.toInt()} mm'),
                        selected: style.marginMm == m,
                        onSelected: (_) => update(style.copyWith(marginMm: m)),
                      ),
                  ]),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Aplicar a todas las páginas'),
                    value: allPages,
                    onChanged: (v) {
                      setSheet(() => allPages = v);
                      onChanged(style, allPages);
                    },
                  ),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );
}
