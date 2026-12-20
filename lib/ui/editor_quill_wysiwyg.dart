import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';

/// Editor WYSIWYG Quill per i campi salvati come Delta JSONB.
class EditorQuillWysiwyg extends StatefulWidget {
  const EditorQuillWysiwyg({
    super.key,
    this.valoreIniziale,
    this.etichetta,
    this.onChanged,
    this.solaLettura = false,
    this.mostraToolbar = true,
    this.minHeight = 180,
  });

  final Object? valoreIniziale;
  final String? etichetta;
  final ValueChanged<String>? onChanged;
  final bool solaLettura;
  final bool mostraToolbar;
  final double minHeight;

  @override
  State<EditorQuillWysiwyg> createState() => _EditorQuillWysiwygState();
}

class _EditorQuillWysiwygState extends State<EditorQuillWysiwyg> {
  late final QuillController _controller;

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
    final editor = SizedBox(
      height: widget.minHeight,
      child: QuillEditor.basic(
        controller: _controller,
        config: const QuillEditorConfig(
          scrollable: true,
          padding: const EdgeInsets.all(12),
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
          SizedBox(
            height: 52,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: QuillSimpleToolbar(
                controller: _controller,
                config: const QuillSimpleToolbarConfig(
                  multiRowsDisplay: false,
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
            ),
          ),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: Theme.of(context).colorScheme.outline),
            borderRadius: BorderRadius.circular(8),
          ),
          child: editor,
        ),
      ],
    );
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
