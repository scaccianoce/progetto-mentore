import 'dart:async';

import 'package:flutter/material.dart';

import '../supporto/utilita.dart';
import 'dinamico_schema.dart';
import 'editor_quill_wysiwyg.dart';

/// Visualizza un campo e consente di modificarlo singolarmente dal menu ⋮.
/// Il salvataggio viene delegato alla pagina chiamante.
class InlineCampoModifica extends StatefulWidget {
  const InlineCampoModifica({
    super.key,
    required this.campo,
    required this.valore,
    required this.onSalva,
    this.modificabile = true,
    this.etichetta,
  });

  final CampoDatabase campo;
  final dynamic valore;
  final FutureOr<void> Function(dynamic valore) onSalva;
  final bool modificabile;
  final String? etichetta;

  @override
  State<InlineCampoModifica> createState() => _InlineCampoModificaState();
}

class _InlineCampoModificaState extends State<InlineCampoModifica> {
  bool _inModifica = false;
  bool _salvataggio = false;
  final _controller = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  dynamic _valoreLocale;

  @override
  void initState() {
    super.initState();
    _sincronizza();
  }

  @override
  void didUpdateWidget(covariant InlineCampoModifica oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.valore != widget.valore && !_inModifica) _sincronizza();
  }

  void _sincronizza() {
    _valoreLocale = widget.valore;
    _controller.text = widget.valore?.toString() ?? '';
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: const Duration(milliseconds: 180),
    child: _inModifica ? _editor(context) : _lettura(context),
  );

  Widget _lettura(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(widget.etichetta ?? widget.campo.etichetta),
    subtitle: Text(_testoValore()),
    trailing: widget.modificabile
        ? PopupMenuButton<String>(
            tooltip: 'Azioni',
            onSelected: (_) => setState(() {
              _sincronizza();
              _inModifica = true;
            }),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'modifica', child: Text('Modifica')),
            ],
          )
        : null,
  );

  String _testoValore() {
    final valore = widget.valore;
    if (widget.campo.tipo == TipoCampoDinamico.data) {
      return formattaData(valore, valoreAssente: '—');
    }
    if (widget.campo.tipo == TipoCampoDinamico.dataOra) {
      return formattaDataOra(valore, valoreAssente: '—');
    }
    if (valore is bool) return valore ? 'Sì' : 'No';
    return valore?.toString().trim().isNotEmpty == true ? valore.toString() : '—';
  }

  Widget _editor(BuildContext context) {
    final contenuto = switch (widget.campo.tipo) {
      TipoCampoDinamico.data || TipoCampoDinamico.dataOra => _dataEditor(context),
      TipoCampoDinamico.scelta || TipoCampoDinamico.relazione => _sceltaEditor(),
      TipoCampoDinamico.testoFormattato => EditorQuillWysiwyg(
          valoreIniziale: _valoreLocale,
          etichetta: widget.campo.etichetta,
          onSalva: (delta) async => _controller.text = delta,
        ),
      TipoCampoDinamico.booleano => SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(widget.campo.etichetta),
          value: _valoreLocale == true,
          onChanged: (v) => setState(() => _valoreLocale = v),
        ),
      _ => TextFormField(
          controller: _controller,
          autofocus: true,
          minLines: widget.campo.tipo == TipoCampoDinamico.testoMultiriga ? 3 : 1,
          maxLines: widget.campo.tipo == TipoCampoDinamico.testoMultiriga ? 8 : 1,
          keyboardType: _eUrl
              ? TextInputType.url
              : TextInputType.text,
          decoration: InputDecoration(labelText: widget.campo.etichetta),
          validator: _valida,
        ),
    };
    return Form(
      key: _formKey,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: contenuto),
        IconButton(tooltip: 'Annulla', onPressed: _annulla, icon: const Icon(Icons.close)),
        IconButton(tooltip: 'Salva', onPressed: _salvataggio ? null : _salva, icon: const Icon(Icons.check)),
      ]),
    );
  }

  Widget _dataEditor(BuildContext context) => InputDecorator(
    decoration: InputDecoration(labelText: widget.campo.etichetta),
    child: Row(children: [
      Expanded(child: Text(_valoreLocale == null ? 'Nessuna data' : _testoDataLocale())),
      IconButton(icon: const Icon(Icons.calendar_today), onPressed: () async {
        final iniziale = dataDa(_valoreLocale) ?? DateTime.now();
        final data = await showDatePicker(context: context, initialDate: iniziale, firstDate: DateTime(1900), lastDate: DateTime(2200));
        if (data != null && mounted) setState(() => _valoreLocale = data);
      }),
    ]),
  );

  String _testoDataLocale() => widget.campo.tipo == TipoCampoDinamico.dataOra
      ? formattaDataOra(_valoreLocale) : formattaData(_valoreLocale);

  Widget _sceltaEditor() => DropdownButtonFormField<String?>(
    initialValue: _valoreLocale?.toString(),
    isExpanded: true,
    decoration: InputDecoration(labelText: widget.campo.etichetta),
    items: widget.campo.valoriScelta.map((v) => DropdownMenuItem<String?>(value: v, child: Text(v))).toList(),
    onChanged: (v) => setState(() => _valoreLocale = v),
  );

  String? _valida(String? value) {
    if (widget.campo.obbligatorio && (value == null || value.trim().isEmpty)) return 'Campo obbligatorio';
    if (_eUrl && value != null && Uri.tryParse(value)?.hasScheme != true) return 'URL non valido';
    return null;
  }

  dynamic _valoreDaSalvare() {
    if (widget.campo.tipo == TipoCampoDinamico.booleano) return _valoreLocale;
    if (widget.campo.tipo == TipoCampoDinamico.data || widget.campo.tipo == TipoCampoDinamico.dataOra) return _valoreLocale;
    return _controller.text.trim();
  }

  bool get _eUrl => widget.campo.nome.toLowerCase().endsWith('url') ||
      widget.campo.tipoDatabase.toLowerCase() == 'url';

  Future<void> _salva() async {
    if (!(_formKey.currentState?.validate() ?? true)) return;
    setState(() => _salvataggio = true);
    try { await widget.onSalva(_valoreDaSalvare()); if (mounted) setState(() => _inModifica = false); }
    finally { if (mounted) setState(() => _salvataggio = false); }
  }

  void _annulla() { _sincronizza(); setState(() => _inModifica = false); }
}
