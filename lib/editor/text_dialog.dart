import 'package:flutter/material.dart';

import '../render/raster.dart';

typedef TextResult = ({String text, double fontSize});

/// Editor de texto con vista previa de las fórmulas `$…$`.
/// Devuelve null si se cancela; texto vacío = eliminar.
Future<TextResult?> showTextDialog(
  BuildContext context, {
  required String text,
  required double fontSize,
  required Color color,
}) {
  final ctrl = TextEditingController(text: text);
  var size = fontSize;
  return showDialog<TextResult>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setD) => AlertDialog(
        title: Text(text.isEmpty ? 'Nuevo texto' : 'Editar texto'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                minLines: 2,
                maxLines: 6,
                decoration: const InputDecoration(
                  hintText: r'Escribe… fórmulas entre $: $x^2 + \frac{1}{2}$',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setD(() {}),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                children: [
                  for (final s in const [12.0, 18.0, 24.0, 36.0])
                    ChoiceChip(label: Text('${s.toInt()}'), selected: size == s, onSelected: (_) => setD(() => size = s)),
                ],
              ),
              const SizedBox(height: 12),
              Text('Vista previa', style: Theme.of(c).textTheme.labelMedium),
              const SizedBox(height: 4),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(minHeight: 48, maxHeight: 220),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.computeLuminance() > 0.6 ? const Color(0xFF1E2124) : Colors.white,
                  border: Border.all(color: Colors.black12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SingleChildScrollView(child: richText(ctrl.text, size, color)),
              ),
            ],
          ),
        ),
        actions: [
          if (text.isNotEmpty)
            TextButton(onPressed: () => Navigator.pop(c, (text: '', fontSize: size)), child: const Text('Eliminar')),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, (text: ctrl.text, fontSize: size)), child: const Text('Aceptar')),
        ],
      ),
    ),
  );
}

const _stickers = [
  '✅', '❌', '⭐', '❗', '❓', '💡', '📌', '👍', '🎯', '🔥', '⚠️', '🏆', //
  '😊', '🤔', '❤️', '✏️', '📐', '📏', '🧮', '📝', '1️⃣', '2️⃣', '3️⃣', '4️⃣', //
  '∑', '∫', '√', 'π', '∞', '≠', '≈', '≤', '≥', '±', '∈', '∀', '∃', '⇒', '⇔', '∠', '⊥', '∥', '△', '°',
];

Future<String?> showStickerSheet(BuildContext context) => showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: GridView.extent(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          maxCrossAxisExtent: 56,
          children: [
            for (final s in _stickers)
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => Navigator.pop(c, s),
                child: Center(child: Text(s, style: const TextStyle(fontSize: 28))),
              ),
          ],
        ),
      ),
    );
