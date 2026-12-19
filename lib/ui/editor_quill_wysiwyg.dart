import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';

/// Editor WYSIWYG Quill per i campi salvati come Delta JSONB.
class EditorQuillWysiwyg extends StatefulWidget {
  const EditorQuillWysiwyg({
    super.key,
    this.valoreIniziale,
    this.etichetta,
    this.onSalva,
    this.onChanged,
    this.solaLettura = false,
    this.mostraToolbar = true,
    this.minHeight = 180,
  });

  final Object? valoreIniziale;
  final String? etichetta;
  final Future<void> Function(String deltaJson)? onSalva;
  final ValueChanged<String>? onChanged;
  final bool solaLettura;
  final bool mostraToolbar;
  final double minHeight;

  @override
  State<EditorQuillWysiwyg> createState() => _EditorQuillWysiwygState();
}

class _EditorQuillWysiwygState extends State<EditorQuillWysiwyg> {
  late final QuillController _controller;
  bool _salvataggio = false;

  @override
  void initState() {
    super.initState();
    _controller = QuillController(
      document: _documentDaValore(widget.valoreIniziale),
      selection: const TextSelection.collapsed(offset: 0),
    );
    _controller.readOnly = widget.solaLettura;
    _controller.addListener(_notificaModifica);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _notificaModifica() {
    widget.onChanged?.call(jsonEncode(_controller.document.toDelta().toJson()));
  }

  @override
  Widget build(BuildContext context) {
    final editor = ConstrainedBox(
      constraints: BoxConstraints(minHeight: widget.minHeight),
      child: QuillEditor.basic(
        controller: _controller,
        config: QuillEditorConfig(
          padding: const EdgeInsets.all(12),
          placeholder: widget.etichetta,
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.etichetta != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              widget.etichetta!,
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ),
        if (widget.mostraToolbar && !widget.solaLettura)
          QuillSimpleToolbar(
            controller: _controller,
            config: const QuillSimpleToolbarConfig(
              showFontFamily: false,
              showColorButton: false,
              showBackgroundColorButton: false,
              showAlignmentButtons: false,
              showHeaderStyle: false,
              showListNumbers: true,
              showListBullets: true,
              showQuote: false,
              showCodeBlock: false,
              showLink: false,
              showUndo: true,
              showRedo: true,
            ),
          ),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: Theme.of(context).colorScheme.outline),
            borderRadius: BorderRadius.circular(8),
          ),
          child: editor,
        ),
        if (widget.onSalva != null && !widget.solaLettura)
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: _salvataggio ? null : _salva,
              icon: const Icon(Icons.save),
              label: const Text('Salva'),
            ),
          ),
      ],
    );
  }

  Future<void> _salva() async {
    final callback = widget.onSalva;
    if (callback == null) return;
    setState(() => _salvataggio = true);
    try {
      await callback(jsonEncode(_controller.document.toDelta().toJson()));
    } finally {
      if (mounted) setState(() => _salvataggio = false);
    }
  }

  Document _documentDaValore(Object? valore) {
    if (valore is Map && valore['ops'] is List) {
      return Document.fromJson(List<dynamic>.from(valore['ops'] as List));
    }
    final testo = valore?.toString().trim() ?? '';
    if (testo.isNotEmpty) {
      try {
        final decoded = jsonDecode(testo);
        if (decoded is Map && decoded['ops'] is List) {
          return Document.fromJson(List<dynamic>.from(decoded['ops'] as List));
        }
      } catch (_) {}
    }
    return Document()..insert(0, testo.isEmpty ? '\n' : '$testo\n');
  }
}
