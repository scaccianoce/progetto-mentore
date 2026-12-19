import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../ui/dinamico_schema.dart';
import '../../../app/app_core.dart';
import '../../../supporto/utilita.dart';
import 'notifiche_backoffice_controller.dart';

String _etichettaTipoEvento(String? valore) {
  return switch (valore) {
    'insert' || 'nuovo_inserimento' => 'Nuovo inserimento',
    'update' || 'aggiornamento' => 'Aggiornamento',
    'data' || 'reminder_prima_data' => 'Reminder prima o dopo la data',
    'reminder_giorno_data' => 'Reminder il giorno stesso',
    'reminder_dopo_data' => 'Reminder dopo la data',
    'programmata' => 'Data prefissata',
    _ => (valore ?? '').trim().isEmpty ? 'Manuale' : valore!,
  };
}

String _etichettaDestinatari(String? valore, {String? annoPreparazione}) {
  return switch (valore) {
    'tutti' => 'Tutti',
    'participant' || 'partecipanti' =>
      annoPreparazione == null
          ? 'Partecipanti'
          : 'Partecipanti · $annoPreparazione',
    'mentor' => 'Mentori',
    'mentee' => 'Mentee',
    'senior' => 'Senior',
    'coordinatori' => 'Coordinatori',
    'amministratori' => 'Amministratori',
    'mentor_senior' => 'Mentori e senior',
    'mentor_senior_mentee' => 'Mentori, senior e mentee',
    'iscritti_evento' => 'Iscritti all\'evento',
    'iscritti_house_of_mentore' => 'Iscritti House of Mentore',
    'manuale' => 'Persone selezionate',
    _ => valore ?? '',
  };
}

const _tabellaRegoleMentoraggi = 'vista_mentoraggi';
const _tipiRegoleMentoraggi = <String>{'data', 'programmata'};
const _destinatariRegoleMentoraggi = <String>{
  'mentor',
  'mentee',
  'senior',
  'mentor_senior',
  'mentor_senior_mentee',
};

String _etichettaCanali({required bool inviaPush, required bool inviaEmail}) {
  if (inviaPush && inviaEmail) return 'Push + Email';
  if (inviaPush) return 'Solo push';
  if (inviaEmail) return 'Solo email';
  return 'Nessun canale';
}

/// Backoffice notifiche riservato a owner e organizer.
///
/// Il router/menu applicano il controllo di ruolo; le RLS DB devono mantenere
/// lo stesso vincolo lato server.
///
/// Il controller è creato qui e vive quanto la pagina: viene passato alle due
/// schede (Messaggi/Regole) e ai loro dialog invece di essere condiviso come
/// istanza globale.
class NotificheBackofficePage extends StatefulWidget {
  const NotificheBackofficePage({super.key});

  @override
  State<NotificheBackofficePage> createState() =>
      _NotificheBackofficePageState();
}

class _NotificheBackofficePageState extends State<NotificheBackofficePage> {
  late final NotificheBackofficeController controller;

  @override
  void initState() {
    super.initState();
    controller = NotificheBackofficeController();
  }

  /// Costruisce l’interfaccia grafica di questo componente.
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        body: SafeArea(
          minimum: const EdgeInsets.all(16),
          child: Column(
            children: <Widget>[
              Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: double.infinity,
                  child: Text(
                    'Notifiche',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const TabBar(
                tabs: <Widget>[
                  Tab(
                    icon: Icon(Icons.notifications_outlined),
                    text: 'Messaggi',
                  ),
                  Tab(
                    icon: Icon(Icons.rule_outlined),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('Regole', maxLines: 1),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Expanded(
                child: TabBarView(
                  children: <Widget>[
                    NotificheMessaggiBackofficePage(controller: controller),
                    NotificheRegoleBackofficePage(controller: controller),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// SEZIONE INCORPORATA DA notifiche_backoffice_messaggi.dart
// ============================================================================

// ============================================================================
// MESSAGGI
// ============================================================================

/// Pagina dedicata a notifiche messaggi backoffice.
class NotificheMessaggiBackofficePage extends StatefulWidget {
  const NotificheMessaggiBackofficePage({super.key, required this.controller});

  final NotificheBackofficeController controller;

  @override
  State<NotificheMessaggiBackofficePage> createState() =>
      _NotificheMessaggiBackofficePageState();
}

/// Stato interno della pagina; coordina rendering e interazioni della UI.
class _NotificheMessaggiBackofficePageState
    extends State<NotificheMessaggiBackofficePage> {
  SchemaDatabase? _schema;
  List<Map<String, dynamic>> _messaggi = const [];
  bool _caricamento = true;
  String? _errore;

  /// Inizializza lo stato della pagina e avvia le operazioni iniziali necessarie.
  @override
  void initState() {
    super.initState();
    _carica();
  }

  /// Gestisce l’operazione interna “carica” della pagina.
  Future<void> _carica() async {
    setState(() {
      _caricamento = true;
      _errore = null;
    });
    try {
      final risultati = await Future.wait<dynamic>([
        widget.controller.caricaSchemaDatabase(),
        widget.controller.caricaMessaggi(),
      ]);
      if (!mounted) return;
      setState(() {
        _schema = risultati[0] as SchemaDatabase;
        _messaggi = (risultati[1] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList(growable: false);
      });
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _errore = AppErrorMapper.converti(
          e,
          messaggioGenerico: 'Impossibile caricare i messaggi.',
        ).messaggio,
      );
    } finally {
      if (mounted) setState(() => _caricamento = false);
    }
  }

  /// Gestisce l’operazione interna “programmato modificabile” della pagina.
  bool _programmatoModificabile(Map<String, dynamic> messaggio) {
    return messaggio['stato']?.toString() == 'programmato' &&
        messaggio['inviata_at'] == null;
  }

  /// Gestisce l’operazione interna “ritentabile” della pagina.
  bool _ritentabile(Map<String, dynamic> messaggio) =>
      widget.controller.messaggioRitentabile(messaggio);

  /// Costruisce l’interfaccia grafica di questo componente.
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                'Messaggi',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            IconButton(
              tooltip: 'Aggiorna',
              onPressed: _caricamento ? null : _carica,
              icon: const Icon(Icons.refresh),
            ),
            IconButton(
              tooltip: 'Nuova notifica manuale',
              onPressed: _schema == null ? null : _nuovoMessaggio,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_caricamento) const LinearProgressIndicator(),
        if (_errore != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(_errore!),
          ),
        Expanded(
          child: _messaggi.isEmpty && !_caricamento
              ? const Center(child: Text('Nessun messaggio.'))
              : ListView.separated(
                  itemCount: _messaggi.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final m = _messaggi[index];
                    final modificabile = _programmatoModificabile(m);
                    final inviaPush = m['invia_push'] != false;
                    final inviaEmail = m['invia_email'] == true;
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.notifications_outlined),
                        title: Text(m['titolo']?.toString() ?? 'Notifica'),
                        subtitle: Text(
                          '${m['anno_accademico'] ?? ''} · '
                          '${_etichettaDestinatari(m['destinatari']?.toString())} · '
                          '${_etichettaCanali(inviaPush: inviaPush, inviaEmail: inviaEmail)} · '
                          '${m['stato'] ?? ''}${m['programmata_per'] == null ? '' : ' · ${_formattaValoreData(m['programmata_per'])}'}',
                        ),
                        trailing: Wrap(
                          spacing: 2,
                          children: <Widget>[
                            IconButton(
                              tooltip: 'Stato destinatari',
                              onPressed: () => _mostraDestinatari(m),
                              icon: const Icon(Icons.people_outline),
                            ),
                            if (_ritentabile(m))
                              IconButton(
                                tooltip: 'Riprova invio',
                                onPressed: () => _ritentaInvio(m),
                                icon: const Icon(Icons.refresh_outlined),
                              ),
                            if (modificabile)
                              IconButton(
                                tooltip: 'Modifica notifica programmata',
                                onPressed: () => _modificaMessaggio(m),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                            IconButton(
                              tooltip: 'Elimina notifica',
                              onPressed: () => _eliminaMessaggio(m),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// Ritenta invio.
  Future<void> _ritentaInvio(Map<String, dynamic> messaggio) async {
    final id = messaggio['id']?.toString();
    if (id == null || id.isEmpty) return;

    try {
      await widget.controller.ritentaInvio(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nuovo tentativo di invio completato.')),
      );
      await _carica();
    } catch (e) {
      if (!mounted) return;
      final eccezione = AppErrorMapper.converti(
        e,
        messaggioGenerico: 'Nuovo tentativo non riuscito.',
      );
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(eccezione.messaggio)));
    }
  }

  /// Avvia la creazione di messaggio.
  Future<void> _nuovoMessaggio() async {
    final schema = _schema;
    if (schema == null) return;
    final salvato = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _MessaggioManualeDialog(
        controller: widget.controller,
        schema: schema,
      ),
    );
    if (salvato == true) await _carica();
  }

  /// Gestisce la modifica di messaggio.
  Future<void> _modificaMessaggio(Map<String, dynamic> messaggio) async {
    final schema = _schema;
    if (schema == null || !_programmatoModificabile(messaggio)) return;
    final salvato = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _MessaggioManualeDialog(
        controller: widget.controller,
        schema: schema,
        messaggioEsistente: messaggio,
      ),
    );
    if (salvato == true) await _carica();
  }

  /// Elimina messaggio.
  Future<void> _eliminaMessaggio(Map<String, dynamic> messaggio) async {
    final id = messaggio['id']?.toString();
    if (id == null || id.isEmpty) return;

    final conferma =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Elimina notifica'),
            content: Text(
              'Vuoi eliminare definitivamente "${messaggio['titolo'] ?? 'questa notifica'}"?\n\n'
              'Saranno eliminati anche i destinatari già associati alla notifica.',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Annulla'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Elimina'),
              ),
            ],
          ),
        ) ??
        false;
    if (!conferma) return;

    try {
      await widget.controller.eliminaMessaggio(id);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Notifica eliminata.')));
      await _carica();
    } catch (e) {
      if (!mounted) return;
      final eccezione = AppErrorMapper.converti(
        e,
        messaggioGenerico: 'Eliminazione non riuscita.',
      );
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(eccezione.messaggio)));
    }
  }

  /// Mostra destinatari.
  Future<void> _mostraDestinatari(Map<String, dynamic> messaggio) async {
    final id = messaggio['id']?.toString();
    if (id == null || id.isEmpty) return;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _DestinatariMessaggioDialog(
        controller: widget.controller,
        messaggioId: id,
        titolo: messaggio['titolo']?.toString() ?? 'Notifica',
      ),
    );
  }

  /// Gestisce l’operazione interna “formatta valore data” della pagina.
  String _formattaValoreData(Object? valore) {
    if (valore == null) return '';
    final data = DateTime.tryParse(valore.toString());
    if (data == null) return valore.toString();
    return formattaDataOra(data, valoreAssente: '', locale: true);
  }
}

// ============================================================================
// SEZIONE INCORPORATA DA notifiche_backoffice_destinatari_dialog.dart
// ============================================================================

/// Modello o componente interno “DestinatariMessaggioDialog” usato esclusivamente da questo file.
class _DestinatariMessaggioDialog extends StatefulWidget {
  const _DestinatariMessaggioDialog({
    required this.controller,
    required this.messaggioId,
    required this.titolo,
  });

  final NotificheBackofficeController controller;
  final String messaggioId;
  final String titolo;

  @override
  State<_DestinatariMessaggioDialog> createState() =>
      _DestinatariMessaggioDialogState();
}

/// Stato interno della pagina; coordina rendering e interazioni della UI.
class _DestinatariMessaggioDialogState
    extends State<_DestinatariMessaggioDialog> {
  bool _caricamento = true;
  String? _errore;
  List<Map<String, dynamic>> _destinatari = const [];

  /// Inizializza lo stato della pagina e avvia le operazioni iniziali necessarie.
  @override
  void initState() {
    super.initState();
    _carica();
  }

  /// Gestisce l’operazione interna “carica” della pagina.
  Future<void> _carica() async {
    setState(() {
      _caricamento = true;
      _errore = null;
    });
    try {
      final destinatari = await widget.controller.caricaDestinatari(
        widget.messaggioId,
      );
      if (!mounted) return;
      setState(() => _destinatari = destinatari);
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _errore = AppErrorMapper.converti(
          e,
          messaggioGenerico: 'Impossibile caricare i destinatari.',
        ).messaggio,
      );
    } finally {
      if (mounted) setState(() => _caricamento = false);
    }
  }

  /// Costruisce l’interfaccia grafica di questo componente.
  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Destinatari · ${widget.titolo}'),
      content: SizedBox(
        width: 850,
        height: 520,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (_caricamento) const LinearProgressIndicator(),
            if (_errore != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_errore!),
              ),
            if (!_caricamento && _errore == null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('${_destinatari.length} destinatari'),
              ),
            Expanded(
              child: _destinatari.isEmpty && !_caricamento
                  ? const Center(child: Text('Nessun destinatario.'))
                  : ListView.separated(
                      itemCount: _destinatari.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final d = _destinatari[index];
                        final nome = '${d['cognome'] ?? ''} ${d['nome'] ?? ''}'
                            .trim();
                        final pushErrore = d['push_errore']?.toString().trim();
                        final emailErrore = d['email_errore']
                            ?.toString()
                            .trim();
                        return ListTile(
                          leading: CircleAvatar(child: Text('${index + 1}')),
                          title: Text(
                            nome.isEmpty
                                ? d['user_id']?.toString() ?? 'Utente'
                                : nome,
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              if ((d['email_unipa']?.toString() ?? '')
                                  .isNotEmpty)
                                Text(d['email_unipa'].toString()),
                              Text(
                                'Push: ${d['push_stato'] ?? d['stato'] ?? ''}'
                                '${d['push_inviata_at'] == null ? '' : ' · inviato ${_formattaDataDb(d['push_inviata_at'])}'}',
                              ),
                              Text(
                                'Email: ${d['email_stato'] ?? 'non_richiesta'}'
                                '${d['email_programmata_per'] == null ? '' : ' · prevista ${_formattaDataDb(d['email_programmata_per'])}'}'
                                '${d['email_inviata_at'] == null ? '' : ' · inviata ${_formattaDataDb(d['email_inviata_at'])}'}',
                              ),
                              if (d['letto_at'] != null)
                                Text(
                                  'Letta il ${_formattaDataDb(d['letto_at'])}',
                                ),
                              if (pushErrore != null && pushErrore.isNotEmpty)
                                Text('Errore push: $pushErrore'),
                              if (emailErrore != null && emailErrore.isNotEmpty)
                                Text('Errore email: $emailErrore'),
                            ],
                          ),
                          trailing: _iconaStato(d['push_stato']?.toString()),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        IconButton(
          tooltip: 'Aggiorna',
          onPressed: _caricamento ? null : _carica,
          icon: const Icon(Icons.refresh),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Chiudi'),
        ),
      ],
    );
  }

  /// Gestisce l’operazione interna “icona stato” della pagina.
  Widget _iconaStato(String? stato) {
    return switch (stato) {
      'inviato' => const Icon(Icons.check_circle_outline),
      'letto' => const Icon(Icons.mark_email_read_outlined),
      'errore' => const Icon(Icons.error_outline),
      'escluso_inattivo' => const Icon(Icons.person_off_outlined),
      'senza_dispositivo' => const Icon(Icons.phonelink_erase_outlined),
      _ => const Icon(Icons.schedule_outlined),
    };
  }
}

// ============================================================================
// SEZIONE INCORPORATA DA notifiche_backoffice_messaggio_dialog.dart
// ============================================================================

/// Modello o componente interno “MessaggioManualeDialog” usato esclusivamente da questo file.
class _MessaggioManualeDialog extends StatefulWidget {
  const _MessaggioManualeDialog({
    required this.controller,
    required this.schema,
    this.messaggioEsistente,
  });

  final NotificheBackofficeController controller;
  final SchemaDatabase schema;
  final Map<String, dynamic>? messaggioEsistente;

  @override
  State<_MessaggioManualeDialog> createState() =>
      _MessaggioManualeDialogState();
}

/// Stato interno della pagina; coordina rendering e interazioni della UI.
class _MessaggioManualeDialogState extends State<_MessaggioManualeDialog> {
  final _titolo = TextEditingController();
  final _messaggio = TextEditingController();
  String? _destinatari;
  String? _riferimentoId;
  String? _annoPreparazione;
  DateTime? _programmataPer;
  bool _inviaPush = true;
  bool _inviaEmail = false;
  List<Map<String, dynamic>> _opzioni = const [];
  final Set<String> _utentiManuali = <String>{};
  bool _caricamentoOpzioni = false;
  bool _salvataggio = false;
  String? _errore;

  bool get _modifica => widget.messaggioEsistente != null;

  List<String> get _tipiDestinatari {
    final valori =
        widget.schema
            .tabella('notifiche_messaggi')
            ?.campo('destinatari')
            ?.valoriScelta ??
        const <String>[];
    final consentiti = valori
        .where((v) => v != 'anno_accademico' && v != 'relazionale')
        .toList(growable: false);
    return consentiti;
  }

  /// Inizializza lo stato della pagina e avvia le operazioni iniziali necessarie.
  @override
  void initState() {
    super.initState();
    final esistente = widget.messaggioEsistente;
    if (esistente != null) {
      _titolo.text = esistente['titolo']?.toString() ?? '';
      _messaggio.text = esistente['messaggio']?.toString() ?? '';
      _destinatari = esistente['destinatari']?.toString();
      _inviaPush = esistente['invia_push'] != false;
      _inviaEmail = esistente['invia_email'] == true;
      _programmataPer = DateTime.tryParse(
        esistente['programmata_per']?.toString() ?? '',
      )?.toLocal();

      final config = _configurazione(esistente['destinatari_configurazione']);
      _riferimentoId =
          config['evento_id']?.toString() ??
          config['house_of_mentore_id']?.toString();
      final utenti = config['user_ids'];
      if (utenti is List) {
        _utentiManuali.addAll(utenti.map((e) => e.toString()));
      }

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _caricaOpzioni(_destinatari);
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _caricaAnnoPreparazione();
    });
  }

  Future<void> _caricaAnnoPreparazione() async {
    try {
      final opzioni = await widget.controller.caricaOpzioniDestinatari(
        'anno_accademico',
      );
      final preparazione = opzioni
          .cast<Map<String, dynamic>?>()
          .whereType<Map<String, dynamic>>()
          .firstWhere(
            (r) => r['stato']?.toString() == 'preparazione',
            orElse: () => const <String, dynamic>{},
          );
      final codice = preparazione['codice']?.toString();
      if (!mounted) return;
      setState(
        () => _annoPreparazione = (codice == null || codice.isEmpty)
            ? null
            : codice,
      );
    } catch (_) {
      // Etichetta opzionale: non blocca la compilazione del dialog.
    }
  }

  /// Gestisce l’operazione interna “configurazione” della pagina.
  Map<String, dynamic> _configurazione(Object? valore) {
    if (valore is Map) return Map<String, dynamic>.from(valore);
    if (valore is String && valore.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(valore);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return <String, dynamic>{};
  }

  /// Rilascia listener e controller associati allo stato della pagina.
  @override
  void dispose() {
    _titolo.dispose();
    _messaggio.dispose();
    super.dispose();
  }

  /// Costruisce l’interfaccia grafica di questo componente.
  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        _modifica ? 'Modifica notifica programmata' : 'Nuova notifica manuale',
      ),
      content: SizedBox(
        width: 700,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextField(
                controller: _titolo,
                decoration: const InputDecoration(labelText: 'Titolo'),
              ),
              TextField(
                controller: _messaggio,
                minLines: 4,
                maxLines: null,
                keyboardType: TextInputType.multiline,
                decoration: const InputDecoration(
                  labelText: 'Messaggio',
                  helperText:
                      'Email HTML base: <b>, <i>, <u>, <small>, <big>, <br>, <p>, <ul>, <ol>, <li>.',
                ),
              ),
              DropdownButtonFormField<String>(
                initialValue: _tipiDestinatari.contains(_destinatari)
                    ? _destinatari
                    : null,
                decoration: const InputDecoration(labelText: 'Destinatari'),
                items: _tipiDestinatari
                    .map(
                      (v) => DropdownMenuItem(
                        value: v,
                        child: Text(
                          _etichettaDestinatari(
                            v,
                            annoPreparazione: _annoPreparazione,
                          ),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) async {
                  setState(() {
                    _destinatari = v;
                    _riferimentoId = null;
                    _utentiManuali.clear();
                    _opzioni = const [];
                  });
                  await _caricaOpzioni(v);
                },
              ),
              if (_caricamentoOpzioni) const LinearProgressIndicator(),
              if (_destinatari == 'iscritti_evento')
                _dropdownRiferimento('Evento'),
              if (_destinatari == 'iscritti_house_of_mentore')
                _dropdownRiferimento('House of Mentore'),
              if (_destinatari == 'manuale') _selezioneManuale(),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Invia notifica push'),
                value: _inviaPush,
                onChanged: (v) => setState(() => _inviaPush = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Invia email'),
                subtitle: const Text(
                  'L\'email segue la coda giornaliera configurata.',
                ),
                value: _inviaEmail,
                onChanged: (v) => setState(() => _inviaEmail = v),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Invio'),
                subtitle: Text(
                  _programmataPer == null
                      ? 'Immediato'
                      : 'Programmato: ${formattaDataOra(_programmataPer!)}',
                ),
                trailing: Wrap(
                  children: <Widget>[
                    if (_programmataPer != null)
                      IconButton(
                        tooltip: 'Invio immediato',
                        onPressed: () => setState(() => _programmataPer = null),
                        icon: const Icon(Icons.clear),
                      ),
                    IconButton(
                      tooltip: 'Programma data e ora',
                      onPressed: _scegliDataOra,
                      icon: const Icon(Icons.schedule),
                    ),
                  ],
                ),
              ),
              if (_errore != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_errore!),
                ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _salvataggio ? null : () => Navigator.pop(context, false),
          child: const Text('Annulla'),
        ),
        FilledButton(
          onPressed: _salvataggio ? null : _salva,
          child: Text(
            _modifica
                ? (_programmataPer == null
                      ? 'Salva e invia'
                      : 'Salva modifiche')
                : (_programmataPer == null ? 'Crea e invia' : 'Programma'),
          ),
        ),
      ],
    );
  }

  /// Gestisce l’operazione interna “dropdown riferimento” della pagina.
  Widget _dropdownRiferimento(String label) {
    return DropdownButtonFormField<String>(
      initialValue: _opzioni.any((r) => r['id']?.toString() == _riferimentoId)
          ? _riferimentoId
          : null,
      decoration: InputDecoration(labelText: label),
      items: _opzioni
          .map(
            (r) => DropdownMenuItem<String>(
              value: r['id'].toString(),
              child: Text(_etichettaRecord(r)),
            ),
          )
          .toList(),
      onChanged: (v) => setState(() => _riferimentoId = v),
    );
  }

  /// Gestisce l’operazione interna “selezione manuale” della pagina.
  Widget _selezioneManuale() {
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: const Text('Persone selezionate'),
      subtitle: Text('${_utentiManuali.length} selezionate'),
      children: _opzioni
          .map(
            (r) => CheckboxListTile(
              dense: true,
              value: _utentiManuali.contains(r['user_id']?.toString()),
              title: Text('${r['cognome'] ?? ''} ${r['nome'] ?? ''}'.trim()),
              subtitle: Text(r['email_unipa']?.toString() ?? ''),
              onChanged: (v) {
                final id = r['user_id']?.toString();
                if (id == null) return;
                setState(() {
                  if (v == true) {
                    _utentiManuali.add(id);
                  } else {
                    _utentiManuali.remove(id);
                  }
                });
              },
            ),
          )
          .toList(growable: false),
    );
  }

  /// Carica opzioni.
  Future<void> _caricaOpzioni(String? tipo) async {
    if (tipo == null) return;
    setState(() => _caricamentoOpzioni = true);
    try {
      final opzioni = await widget.controller.caricaOpzioniDestinatari(tipo);
      if (!mounted) return;
      setState(() => _opzioni = opzioni);
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _errore = AppErrorMapper.converti(
          e,
          messaggioGenerico: 'Impossibile caricare le opzioni.',
        ).messaggio,
      );
    } finally {
      if (mounted) setState(() => _caricamentoOpzioni = false);
    }
  }

  /// Gestisce la selezione di data ora.
  Future<void> _scegliDataOra() async {
    final now = DateTime.now();
    final data = await showDatePicker(
      context: context,
      initialDate: _programmataPer ?? now,
      firstDate: now.subtract(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 3650)),
    );
    if (data == null || !mounted) return;
    final ora = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_programmataPer ?? now),
    );
    if (ora == null) return;
    setState(() {
      _programmataPer = DateTime(
        data.year,
        data.month,
        data.day,
        ora.hour,
        ora.minute,
      );
    });
  }

  /// Gestisce l’operazione interna “salva” della pagina.
  Future<void> _salva() async {
    final titolo = _titolo.text.trim();
    final messaggio = _messaggio.text.trim();
    if (titolo.isEmpty || messaggio.isEmpty || _destinatari == null) {
      setState(
        () => _errore = 'Titolo, messaggio e destinatari sono obbligatori.',
      );
      return;
    }
    if ((_destinatari == 'iscritti_evento' ||
            _destinatari == 'iscritti_house_of_mentore') &&
        _riferimentoId == null) {
      setState(() => _errore = 'Seleziona il riferimento.');
      return;
    }
    if (_destinatari == 'manuale' && _utentiManuali.isEmpty) {
      setState(() => _errore = 'Seleziona almeno una persona attiva.');
      return;
    }
    if (!_inviaPush && !_inviaEmail) {
      setState(() => _errore = 'Seleziona almeno un canale di invio.');
      return;
    }

    final config = <String, dynamic>{};
    switch (_destinatari) {
      case 'iscritti_evento':
        config['evento_id'] = _riferimentoId;
        break;
      case 'iscritti_house_of_mentore':
        config['house_of_mentore_id'] = _riferimentoId;
        break;
      case 'manuale':
        config['user_ids'] = _utentiManuali.toList();
        break;
    }

    setState(() {
      _salvataggio = true;
      _errore = null;
    });
    try {
      final payload = <String, dynamic>{
        'anno_accademico': _annoPreparazione ?? '',
        'titolo': titolo,
        'messaggio': messaggio,
        'destinatari': _destinatari,
        'destinatari_configurazione': jsonDecode(jsonEncode(config)),
        'invia_push': _inviaPush,
        'invia_email': _inviaEmail,
        'programmata_per': _programmataPer?.toUtc().toIso8601String(),
        'stato': _programmataPer == null ? 'da_inviare' : 'programmato',
      };

      String? messaggioIdEsistente;

      if (_modifica) {
        final id = widget.messaggioEsistente!['id']?.toString();

        if (id == null || id.isEmpty) {
          throw StateError('ID della notifica programmata non disponibile.');
        }

        messaggioIdEsistente = id;
      }

      if (_modifica &&
          (messaggioIdEsistente == null || messaggioIdEsistente.isEmpty)) {
        throw StateError('ID della notifica programmata non disponibile.');
      }

      final numeroDestinatari = await widget.controller.salvaMessaggio(
        messaggioId: messaggioIdEsistente,
        payload: payload,
        programmato: _programmataPer != null,
      );

      final dettaglioInvio = _programmataPer == null
          ? ' · invio avviato'
          : ' · invio programmato';

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${_modifica ? 'Notifica aggiornata' : 'Notifica creata'} · '
            '$numeroDestinatari destinatari attivi$dettaglioInvio.',
          ),
        ),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _errore = AppErrorMapper.converti(
          e,
          messaggioGenerico: _modifica
              ? 'Modifica della notifica non riuscita.'
              : 'Creazione della notifica non riuscita.',
        ).messaggio,
      );
    } finally {
      if (mounted) setState(() => _salvataggio = false);
    }
  }

  /// Gestisce l’operazione interna “etichetta record” della pagina.
  String _etichettaRecord(Map<String, dynamic> r) {
    final nomeTabella = switch (_destinatari) {
      'iscritti_evento' => 'eventi',
      'iscritti_house_of_mentore' => 'house_of_mentore',
      _ => null,
    };
    if (nomeTabella != null) {
      final tabella = widget.schema.tabella(nomeTabella);
      final campoDescrittivo = tabella?.nomeCampoDescrittivo;
      if (campoDescrittivo != null) {
        final valore = r[campoDescrittivo]?.toString().trim();
        if (valore != null && valore.isNotEmpty) return valore;
      }
    }
    return r['id']?.toString() ?? 'Record';
  }
}

/// Gestisce l’operazione interna “formatta data db” della pagina.
String _formattaDataDb(Object? valore) {
  return formattaDataOra(
    valore,
    valoreAssente: '',
    mantieniValoreNonValido: true,
    locale: true,
  );
}

// ============================================================================
// SEZIONE INCORPORATA DA notifiche_backoffice_regole.dart
// ============================================================================

// ============================================================================
// REGOLE
// ============================================================================

/// Pagina dedicata a notifiche regole backoffice.
class NotificheRegoleBackofficePage extends StatefulWidget {
  const NotificheRegoleBackofficePage({super.key, required this.controller});

  final NotificheBackofficeController controller;

  @override
  State<NotificheRegoleBackofficePage> createState() =>
      _NotificheRegoleBackofficePageState();
}

/// Stato interno della pagina; coordina rendering e interazioni della UI.
class _NotificheRegoleBackofficePageState
    extends State<NotificheRegoleBackofficePage> {
  SchemaDatabase? _schema;
  List<Map<String, dynamic>> _regole = const [];
  bool _caricamento = true;
  String? _errore;

  /// Inizializza lo stato della pagina e avvia le operazioni iniziali necessarie.
  @override
  void initState() {
    super.initState();
    _carica();
  }

  /// Gestisce l’operazione interna “carica” della pagina.
  Future<void> _carica() async {
    setState(() {
      _caricamento = true;
      _errore = null;
    });
    try {
      final risultati = await Future.wait<dynamic>([
        widget.controller.caricaSchemaDatabase(),
        widget.controller.caricaRegole(),
      ]);
      if (!mounted) return;
      setState(() {
        _schema = risultati[0] as SchemaDatabase;
        _regole = (risultati[1] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList(growable: false);
      });
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _errore = AppErrorMapper.converti(
          e,
          messaggioGenerico: 'Impossibile caricare le regole.',
        ).messaggio,
      );
    } finally {
      if (mounted) setState(() => _caricamento = false);
    }
  }

  /// Costruisce l’interfaccia grafica di questo componente.
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                'Regole',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            IconButton(
              tooltip: 'Aggiorna',
              onPressed: _caricamento ? null : _carica,
              icon: const Icon(Icons.refresh),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: _schema == null ? null : () => _modifica(),
              icon: const Icon(Icons.add),
              label: const Text('Nuova regola'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_caricamento) const LinearProgressIndicator(),
        if (_errore != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(_errore!),
          ),
        Expanded(
          child: _regole.isEmpty && !_caricamento
              ? const Center(child: Text('Nessuna regola configurata.'))
              : ListView.separated(
                  itemCount: _regole.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final r = _regole[index];
                    return Card(
                      child: ListTile(
                        leading: Icon(
                          r['attiva'] == true
                              ? Icons.notifications_active_outlined
                              : Icons.notifications_off_outlined,
                        ),
                        title: Text(
                          r['descrizione']?.toString() ??
                              r['codice'].toString(),
                        ),
                        subtitle: Text(_descrizioneRegola(r)),
                        trailing: Wrap(
                          spacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            Switch.adaptive(
                              value: r['attiva'] == true,
                              onChanged: _caricamento
                                  ? null
                                  : (valore) => _impostaAttiva(r, valore),
                            ),
                            IconButton(
                              tooltip: 'Modifica',
                              onPressed: () => _modifica(r),
                              icon: const Icon(Icons.edit_outlined),
                            ),
                            IconButton(
                              tooltip: 'Elimina',
                              onPressed: () => _elimina(r),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// Gestisce l’operazione interna “descrizione regola” della pagina.
  String _descrizioneRegola(Map<String, dynamic> r) {
    final parti = <String>[
      _etichettaTipoEvento(r['tipo_attivazione']?.toString()),
      r['tabella']?.toString() ?? '',
    ];
    final campo = r['campo_data']?.toString();
    if (campo != null && campo.isNotEmpty) {
      final offset = (r['offset_giorni'] as num?)?.toInt() ?? 0;
      parti.add('$campo · ${offset >= 0 ? '+' : ''}$offset giorni');
    }
    final dataProgrammata = r['data_programmata']?.toString();
    if (dataProgrammata != null && dataProgrammata.isNotEmpty) {
      parti.add('invio $dataProgrammata');
    }
    parti.add('→ ${_etichettaDestinatari(r['destinatari']?.toString())}');
    return parti.where((v) => v.isNotEmpty).join(' · ');
  }

  /// Imposta attiva.
  Future<void> _impostaAttiva(Map<String, dynamic> regola, bool valore) async {
    final id = regola['id']?.toString();
    if (id == null || id.isEmpty) return;

    final precedente = regola['attiva'] == true;

    setState(() {
      regola['attiva'] = valore;
    });

    try {
      await widget.controller.impostaRegolaAttiva(id, valore);

      // Il trigger notifiche_regole_config_changed aggiorna automaticamente
      // la configurazione dei trigger sorgente nel database.
      await _carica();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        regola['attiva'] = precedente;
      });

      final eccezione = AppErrorMapper.converti(
        e,
        messaggioGenerico:
            'Impossibile ${valore ? 'attivare' : 'disattivare'} la regola.',
      );
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(eccezione.messaggio)));
    }
  }

  /// Gestisce l’operazione interna “modifica” della pagina.
  Future<void> _modifica([Map<String, dynamic>? regola]) async {
    final schema = _schema;
    if (schema == null) return;
    final salvata = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _RegolaDialog(
        controller: widget.controller,
        schema: schema,
        regola: regola,
      ),
    );
    if (salvata == true) await _carica();
  }

  /// Gestisce l’operazione interna “elimina” della pagina.
  Future<void> _elimina(Map<String, dynamic> regola) async {
    final conferma =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Elimina regola'),
            content: Text(
              'Eliminare “${regola['descrizione'] ?? regola['codice']}”?',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Annulla'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Elimina'),
              ),
            ],
          ),
        ) ??
        false;
    if (!conferma) return;
    try {
      await widget.controller.eliminaRegola(regola['id']);
      await _carica();
    } catch (e) {
      if (!mounted) return;
      final eccezione = AppErrorMapper.converti(
        e,
        messaggioGenerico: 'Impossibile eliminare la regola.',
      );
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(eccezione.messaggio)));
    }
  }
}

// ============================================================================
// SEZIONE INCORPORATA DA notifiche_backoffice_regola_dialog.dart
// ============================================================================

/// Modello o componente interno “RegolaDialog” usato esclusivamente da questo file.
class _RegolaDialog extends StatefulWidget {
  const _RegolaDialog({
    required this.controller,
    required this.schema,
    this.regola,
  });

  final NotificheBackofficeController controller;
  final SchemaDatabase schema;
  final Map<String, dynamic>? regola;

  @override
  State<_RegolaDialog> createState() => _RegolaDialogState();
}

/// Stato interno della pagina; coordina rendering e interazioni della UI.
class _RegolaDialogState extends State<_RegolaDialog> {
  late final TextEditingController _codice;
  late final TextEditingController _descrizione;
  late final TextEditingController _offset;
  late final TextEditingController _titolo;
  late final TextEditingController _messaggio;
  late bool _attiva;
  String? _tipo;
  final String _tabella = _tabellaRegoleMentoraggi;
  String? _campoData;
  String? _destinatari;
  DateTime? _dataProgrammata;
  final List<_CondizioneRegola> _condizioni = <_CondizioneRegola>[];
  bool _soloAnnoCorrente = true;
  bool _inviaPush = true;
  bool _inviaEmail = false;
  bool _salvataggio = false;
  String? _errore;

  CampoDatabase? get _campoTipo =>
      widget.schema.tabella('notifiche_regole')?.campo('tipo_attivazione');
  CampoDatabase? get _campoDestinatari =>
      widget.schema.tabella('notifiche_regole')?.campo('destinatari');

  List<String> get _tipi => (_campoTipo?.valoriScelta ?? const <String>[])
      .where(_tipiRegoleMentoraggi.contains)
      .toList(growable: false);
  List<String> get _destinatariDisponibili =>
      (_campoDestinatari?.valoriScelta ?? const <String>[])
          .where(_destinatariRegoleMentoraggi.contains)
          .toList(growable: false);

  TabellaDatabase? get _tabellaSelezionata => widget.schema.tabella(_tabella);

  List<CampoDatabase> get _campiData => (_tabellaSelezionata?.campi ?? const [])
      .where(
        (c) =>
            c.tipo == TipoCampoDinamico.data ||
            c.tipo == TipoCampoDinamico.dataOra,
      )
      .toList(growable: false);

  List<CampoDatabase> get _campiVisibili =>
      (_tabellaSelezionata?.campi ?? const <CampoDatabase>[])
          .where((campo) => !campo.nascosto)
          .toList(growable: false);

  /// Inizializza lo stato della pagina e avvia le operazioni iniziali necessarie.
  @override
  void initState() {
    super.initState();
    final r = widget.regola;
    _codice = TextEditingController(text: r?['codice']?.toString() ?? '');
    _descrizione = TextEditingController(
      text: r?['descrizione']?.toString() ?? '',
    );
    _offset = TextEditingController(
      text: (r?['offset_giorni'] ?? 0).toString(),
    );
    _titolo = TextEditingController(
      text: r?['titolo_template']?.toString() ?? '',
    );
    _messaggio = TextEditingController(
      text: r?['messaggio_template']?.toString() ?? '',
    );
    _attiva = r?['attiva'] != false;
    _tipo = r?['tipo_attivazione']?.toString();
    _campoData = r?['campo_data']?.toString();
    _destinatari = r?['destinatari']?.toString();
    _inviaPush = r?['invia_push'] != false;
    _inviaEmail = r?['invia_email'] == true;
    _dataProgrammata = DateTime.tryParse(
      r?['data_programmata']?.toString() ?? '',
    )?.toLocal();
    final config = r?['configurazione'];
    if (config is Map) {
      _soloAnnoCorrente = config['solo_anno_corrente'] != false;
      if (config['condizioni'] is List) {
        for (final raw in config['condizioni'] as List) {
          if (raw is Map) {
            _condizioni.add(
              _CondizioneRegola(
                tabella: _tabella,
                campo: raw['campo']?.toString(),
                operatore: raw['operatore']?.toString() ?? 'eq',
                valore: raw['valore']?.toString(),
              ),
            );
          }
        }
      }
    }
  }

  /// Rilascia listener e controller associati allo stato della pagina.
  @override
  void dispose() {
    _codice.dispose();
    _descrizione.dispose();
    _offset.dispose();
    _titolo.dispose();
    _messaggio.dispose();
    super.dispose();
  }

  /// Costruisce l’interfaccia grafica di questo componente.
  @override
  Widget build(BuildContext context) {
    final programmata = _tipo == 'programmata';
    final temporale = _tipo == 'data';

    return AlertDialog(
      title: Text(widget.regola == null ? 'Nuova regola' : 'Modifica regola'),
      content: SizedBox(
        width: 700,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextField(
                controller: _codice,
                decoration: const InputDecoration(labelText: 'Codice'),
              ),
              TextField(
                controller: _descrizione,
                decoration: const InputDecoration(labelText: 'Descrizione'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Regola attiva'),
                value: _attiva,
                onChanged: (v) => setState(() => _attiva = v),
              ),
              DropdownButtonFormField<String>(
                initialValue: _tipi.contains(_tipo) ? _tipo : null,
                decoration: const InputDecoration(
                  labelText: 'Tipo attivazione',
                ),
                items: _tipi
                    .map(
                      (v) => DropdownMenuItem(
                        value: v,
                        child: Text(_etichettaTipoEvento(v)),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setState(() {
                  _tipo = v;
                  if (v != 'data') _campoData = null;
                }),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.view_list_outlined),
                title: const Text('Dati dei mentoraggi'),
                subtitle: Text(
                  _tabellaSelezionata == null
                      ? 'La vista $_tabella non è disponibile: applica prima lo script SQL 33.'
                      : 'Ogni regola viene valutata separatamente per ciascun insegnamento.',
                ),
              ),
              if (temporale) ...<Widget>[
                DropdownButtonFormField<String>(
                  initialValue: _campiData.any((c) => c.nome == _campoData)
                      ? _campoData
                      : null,
                  decoration: const InputDecoration(labelText: 'Campo data'),
                  items: _campiData
                      .map(
                        (c) => DropdownMenuItem(
                          value: c.nome,
                          child: Text(c.etichetta),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => _campoData = v),
                ),
                TextField(
                  controller: _offset,
                  keyboardType: const TextInputType.numberWithOptions(
                    signed: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Offset giorni',
                    helperText:
                        'Valore negativo = prima; positivo = dopo; 0 = stesso giorno.',
                  ),
                ),
              ],
              if (programmata) _selettoreDataProgrammata(),
              if (_tabellaSelezionata != null) ...<Widget>[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Solo anno accademico corrente'),
                  value: _soloAnnoCorrente,
                  onChanged: (v) => setState(() => _soloAnnoCorrente = v),
                ),
                _selettoreCondizioni(),
              ],
              DropdownButtonFormField<String>(
                initialValue: _destinatariDisponibili.contains(_destinatari)
                    ? _destinatari
                    : null,
                decoration: const InputDecoration(labelText: 'Destinatari'),
                items: _destinatariDisponibili
                    .map(
                      (v) => DropdownMenuItem(
                        value: v,
                        child: Text(_etichettaDestinatari(v)),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setState(() => _destinatari = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Notifica push'),
                value: _inviaPush,
                onChanged: (v) => setState(() => _inviaPush = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Email'),
                value: _inviaEmail,
                onChanged: (v) => setState(() => _inviaEmail = v),
              ),
              _campoTemplate(controller: _titolo, etichetta: 'Titolo template'),
              _campoTemplate(
                controller: _messaggio,
                etichetta: 'Messaggio template',
                multilinea: true,
                testoAiuto:
                    'HTML base e link: <b>, <i>, <u>, <br>, <p>, <ul>, <ol>, <li>, <a href="https://...">testo</a>.',
              ),
              if (_errore != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_errore!),
                ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _salvataggio ? null : () => Navigator.pop(context, false),
          child: const Text('Annulla'),
        ),
        FilledButton(
          onPressed: _salvataggio ? null : _salva,
          child: const Text('Salva'),
        ),
      ],
    );
  }

  /// Gestisce l’operazione interna “selettore condizioni” della pagina.
  Widget _selettoreCondizioni() {
    const operatori = <String>[
      'is_null',
      'not_null',
      'eq',
      'neq',
      'true',
      'false',
    ];

    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: const Text('Condizioni opzionali'),
      subtitle: Text(
        _condizioni.isEmpty
            ? 'Nessuna condizione aggiuntiva'
            : '${_condizioni.length} condizioni (tutte devono essere vere)',
      ),
      children: <Widget>[
        for (var i = 0; i < _condizioni.length; i++)
          Builder(
            builder: (context) {
              final condizione = _condizioni[i];
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: <Widget>[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue:
                                  _campiVisibili.any(
                                    (c) => c.nome == condizione.campo,
                                  )
                                  ? condizione.campo
                                  : null,
                              decoration: const InputDecoration(
                                labelText: 'Campo',
                              ),
                              items: _campiVisibili
                                  .map(
                                    (c) => DropdownMenuItem(
                                      value: c.nome,
                                      child: Text(c.etichetta),
                                    ),
                                  )
                                  .toList(growable: false),
                              onChanged: (v) =>
                                  setState(() => condizione.campo = v),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Rimuovi condizione',
                            onPressed: () =>
                                setState(() => _condizioni.removeAt(i)),
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: <Widget>[
                          Expanded(
                            flex: 2,
                            child: DropdownButtonFormField<String>(
                              initialValue:
                                  operatori.contains(condizione.operatore)
                                  ? condizione.operatore
                                  : 'eq',
                              decoration: const InputDecoration(
                                labelText: 'Operatore',
                              ),
                              items: operatori
                                  .map(
                                    (v) => DropdownMenuItem(
                                      value: v,
                                      child: Text(v),
                                    ),
                                  )
                                  .toList(growable: false),
                              onChanged: (v) => setState(
                                () => condizione.operatore = v ?? 'eq',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (!(const <String>{
                            'is_null',
                            'not_null',
                            'true',
                            'false',
                          }).contains(condizione.operatore))
                            Expanded(
                              flex: 3,
                              child: TextFormField(
                                initialValue: condizione.valore,
                                decoration: const InputDecoration(
                                  labelText: 'Valore',
                                ),
                                onChanged: (v) => condizione.valore = v,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _tabellaSelezionata == null
                ? null
                : () => setState(() {
                    _condizioni.add(
                      _CondizioneRegola(
                        tabella: _tabella,
                        campo: _campiVisibili.isEmpty
                            ? null
                            : _campiVisibili.first.nome,
                        operatore: 'eq',
                      ),
                    );
                  }),
            icon: const Icon(Icons.add),
            label: const Text('Aggiungi condizione'),
          ),
        ),
      ],
    );
  }

  Widget _campoTemplate({
    required TextEditingController controller,
    required String etichetta,
    bool multilinea = false,
    String? testoAiuto,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: TextField(
            controller: controller,
            minLines: multilinea ? 5 : 1,
            maxLines: multilinea ? null : 1,
            keyboardType: multilinea
                ? TextInputType.multiline
                : TextInputType.text,
            decoration: InputDecoration(
              labelText: etichetta,
              helperText: testoAiuto,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: PopupMenuButton<String>(
            tooltip: 'Inserisci campo',
            icon: const Icon(Icons.data_object),
            onSelected: (campo) => _inserisciPlaceholder(controller, campo),
            itemBuilder: (context) => _campiVisibili
                .map(
                  (campo) => PopupMenuItem<String>(
                    value: campo.nome,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(campo.etichetta),
                        Text(
                          '{{${campo.nome}}}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                )
                .toList(growable: false),
          ),
        ),
      ],
    );
  }

  void _inserisciPlaceholder(TextEditingController controller, String campo) {
    final placeholder = '{{$campo}}';
    final selezione = controller.selection;
    final inizio = selezione.isValid ? selezione.start : controller.text.length;
    final fine = selezione.isValid ? selezione.end : controller.text.length;
    final testo = controller.text.replaceRange(inizio, fine, placeholder);
    controller.value = TextEditingValue(
      text: testo,
      selection: TextSelection.collapsed(offset: inizio + placeholder.length),
    );
  }

  /// Gestisce l’operazione interna “selettore data programmata” della pagina.
  Widget _selettoreDataProgrammata() {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Data e ora programmata'),
      subtitle: Text(
        _dataProgrammata == null
            ? 'Non selezionata'
            : formattaDataOra(_dataProgrammata!),
      ),
      trailing: IconButton(
        tooltip: 'Seleziona',
        icon: const Icon(Icons.event_outlined),
        onPressed: () async {
          final data = await showDatePicker(
            context: context,
            initialDate: _dataProgrammata ?? DateTime.now(),
            firstDate: DateTime.now().subtract(const Duration(days: 1)),
            lastDate: DateTime.now().add(const Duration(days: 3650)),
          );
          if (data == null || !mounted) return;
          final ora = await showTimePicker(
            context: context,
            initialTime: TimeOfDay.fromDateTime(
              _dataProgrammata ?? DateTime.now(),
            ),
          );
          if (ora == null) return;
          setState(() {
            _dataProgrammata = DateTime(
              data.year,
              data.month,
              data.day,
              ora.hour,
              ora.minute,
            );
          });
        },
      ),
    );
  }

  /// Gestisce l’operazione interna “salva” della pagina.
  Future<void> _salva() async {
    final codice = _codice.text.trim();
    final descrizione = _descrizione.text.trim();
    final titolo = _titolo.text.trim();
    final messaggio = _messaggio.text.trim();
    if (codice.isEmpty ||
        descrizione.isEmpty ||
        _tipo == null ||
        _destinatari == null ||
        titolo.isEmpty ||
        messaggio.isEmpty) {
      setState(() => _errore = 'Compila tutti i campi obbligatori.');
      return;
    }
    if (_tabellaSelezionata == null) {
      setState(
        () => _errore =
            'La vista $_tabella non è disponibile. Applica lo script SQL 33 e ricarica la pagina.',
      );
      return;
    }
    if (_tipo == 'data' && _campoData == null) {
      setState(() => _errore = 'Seleziona il campo data.');
      return;
    }
    if (_tipo == 'programmata' && _dataProgrammata == null) {
      setState(() => _errore = 'Seleziona data e ora programmate.');
      return;
    }
    if (!_inviaPush && !_inviaEmail) {
      setState(
        () => _errore = 'Seleziona almeno un canale: push oppure email.',
      );
      return;
    }
    for (final condizione in _condizioni) {
      if (condizione.campo == null) {
        setState(() => _errore = 'Completa tutte le condizioni opzionali.');
        return;
      }
      condizione.tabella = _tabella;
    }

    final config = <String, dynamic>{
      'solo_anno_corrente': _soloAnnoCorrente,
      'tabella_principale': _tabella,
      'campo_id_principale': 'id',
      'campo_riferimento_destinatari': 'mentoraggio_id',
    };
    if (_condizioni.isNotEmpty) {
      config['condizioni'] = _condizioni
          .where((c) => c.campo != null && c.tabella != null)
          .map(
            (c) => <String, dynamic>{
              'tabella': c.tabella,
              'campo': c.campo,
              'operatore': c.operatore,
              'percorso': const <Map<String, dynamic>>[],
              if (c.valore != null && c.valore!.isNotEmpty) 'valore': c.valore,
            },
          )
          .toList(growable: false);
    }

    final payload = <String, dynamic>{
      'codice': codice,
      'descrizione': descrizione,
      'attiva': _attiva,
      'tipo_attivazione': _tipo,
      'tabella': _tabella,
      'campo_data': _tipo == 'data' ? _campoData : null,
      'offset_giorni': _tipo == 'data'
          ? (int.tryParse(_offset.text.trim()) ?? 0)
          : 0,
      'destinatari': _destinatari,
      'configurazione': jsonDecode(jsonEncode(config)),
      'titolo_template': titolo,
      'messaggio_template': messaggio,
      'invia_push': _inviaPush,
      'invia_email': _inviaEmail,
      'tipo_evento_utente': _tipo == 'programmata'
          ? 'programmata'
          : ((int.tryParse(_offset.text.trim()) ?? 0) < 0
                ? 'reminder_prima_data'
                : (int.tryParse(_offset.text.trim()) ?? 0) == 0
                ? 'reminder_giorno_data'
                : 'reminder_dopo_data'),
    };

    final tabellaRegole = widget.schema.tabella('notifiche_regole');
    if (tabellaRegole?.campo('data_programmata') != null) {
      payload['data_programmata'] = _tipo == 'programmata'
          ? _dataProgrammata?.toUtc().toIso8601String()
          : null;
    }

    setState(() {
      _salvataggio = true;
      _errore = null;
    });
    try {
      final id = widget.regola?['id'];
      await widget.controller.salvaRegola(id: id, valori: payload);
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _errore = AppErrorMapper.converti(
          e,
          messaggioGenerico: 'Salvataggio non riuscito.',
        ).messaggio,
      );
    } finally {
      if (mounted) setState(() => _salvataggio = false);
    }
  }
}

/// Modello o componente interno “CondizioneRegola” usato esclusivamente da questo file.
class _CondizioneRegola {
  _CondizioneRegola({
    this.tabella,
    this.campo,
    this.operatore = 'eq',
    this.valore,
  });

  String? tabella;
  String? campo;
  String operatore;
  String? valore;
}
