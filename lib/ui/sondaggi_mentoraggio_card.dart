import 'package:flutter/material.dart';

import '../dati/repository_database.dart';

const _tipi = <String, String>{
  'visita': 'Mentoraggio insieme',
  'studenti': 'Incontro con gli studenti',
  'confronto': 'Confronto tra mentori dopo il mentoraggio',
  'finale': 'Incontro finale con il mentee',
};

class SondaggiMentoraggioCard extends StatefulWidget {
  const SondaggiMentoraggioCard({
    super.key,
    required this.mentoraggio,
    required this.puoCreare,
    required this.solaLettura,
    required this.onAggiornato,
    this.database,
  });

  final Map<String, dynamic> mentoraggio;
  final bool puoCreare;
  final bool solaLettura;
  final Future<void> Function() onAggiornato;
  final DatabaseRepository? database;

  @override
  State<SondaggiMentoraggioCard> createState() =>
      _SondaggiMentoraggioCardState();
}

class _SondaggiMentoraggioCardState extends State<SondaggiMentoraggioCard> {
  late final DatabaseRepository db = widget.database ?? DatabaseRepository();
  List<Map<String, dynamic>> sondaggi = [];
  bool caricamento = true;
  bool occupato = false;
  String? errore;

  String get mentoraggioId => widget.mentoraggio['id'].toString();

  @override
  void initState() {
    super.initState();
    _carica();
  }

  Future<void> _carica() async {
    setState(() {
      caricamento = true;
      errore = null;
    });
    try {
      final result = await db.rpcElenco(
        'sondaggio_elenco',
        parametri: {'p_mentoraggio_id': mentoraggioId},
      );
      if (mounted) setState(() => sondaggi = result);
    } catch (e) {
      if (mounted) setState(() => errore = e.toString());
    } finally {
      if (mounted) setState(() => caricamento = false);
    }
  }

  Future<void> _esegui(
    String nome,
    Map<String, dynamic> parametri, {
    bool aggiornaMentoraggio = false,
  }) async {
    if (occupato) return;
    setState(() {
      occupato = true;
      errore = null;
    });
    try {
      await db.rpc(nome, parametri: parametri);
      if (aggiornaMentoraggio) await widget.onAggiornato();
      if (mounted) await _carica();
    } catch (e) {
      if (mounted) setState(() => errore = e.toString());
    } finally {
      if (mounted) setState(() => occupato = false);
    }
  }

  Future<void> _aggiorna() async {
    if (occupato) return;
    setState(() => occupato = true);
    try {
      await widget.onAggiornato();
      if (mounted) await _carica();
    } catch (e) {
      if (mounted) setState(() => errore = e.toString());
    } finally {
      if (mounted) setState(() => occupato = false);
    }
  }

  Future<(DateTime, DateTime)?> _scegliIntervallo() async {
    final ora = DateTime.now();
    final giorno = await showDatePicker(
      context: context,
      initialDate: ora,
      firstDate: DateTime(ora.year, ora.month, ora.day),
      lastDate: DateTime(ora.year + 5),
    );
    if (giorno == null || !mounted) return null;
    final inizio = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(ora),
      helpText: 'Ora di inizio',
    );
    if (inizio == null || !mounted) return null;
    final fine = await showTimePicker(
      context: context,
      initialTime: inizio,
      helpText: 'Ora di fine',
    );
    if (fine == null || !mounted) return null;
    final da = DateTime(
      giorno.year,
      giorno.month,
      giorno.day,
      inizio.hour,
      inizio.minute,
    );
    final a = DateTime(
      giorno.year,
      giorno.month,
      giorno.day,
      fine.hour,
      fine.minute,
    );
    if (!da.isAfter(DateTime.now()) || !a.isAfter(da)) {
      setState(
        () => errore =
            'Scegli un intervallo futuro con fine successiva all’inizio.',
      );
      return null;
    }
    return (da, a);
  }

  Future<void> _crea() async {
    final tipo = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Tipo di incontro'),
        children: [
          for (final entry in _tipi.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, entry.key),
              child: Text(entry.value),
            ),
        ],
      ),
    );
    if (tipo == null || !mounted) return;
    final intervallo = await _scegliIntervallo();
    if (intervallo == null || !mounted) return;
    await _esegui('sondaggio_crea', {
      'p_mentoraggio_id': mentoraggioId,
      'p_tipo': tipo,
      'p_inizio': intervallo.$1.toUtc().toIso8601String(),
      'p_fine': intervallo.$2.toUtc().toIso8601String(),
    });
  }

  Future<void> _aggiungi(String sondaggioId) async {
    final intervallo = await _scegliIntervallo();
    if (intervallo == null || !mounted) return;
    await _esegui('sondaggio_aggiungi_opzione', {
      'p_sondaggio_id': sondaggioId,
      'p_inizio': intervallo.$1.toUtc().toIso8601String(),
      'p_fine': intervallo.$2.toUtc().toIso8601String(),
    });
  }

  Future<void> _conferma(
    Map<String, dynamic> sondaggio,
    Map<String, dynamic> opzione,
  ) async {
    final tipo = sondaggio['tipo'] as String;
    String? campo;
    if (tipo == 'visita') {
      final visite = (widget.mentoraggio['data_visita'] is List)
          ? (widget.mentoraggio['data_visita'] as List)
                .whereType<Map>()
                .where((e) => e['user_id'] != null && e['data'] != null)
                .toList()
          : <Map>[];
      campo = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('Quale visita aggiornare?'),
          children: visite.isNotEmpty
              ? [
                  for (final visita in visite)
                    SimpleDialogOption(
                      onPressed: () => Navigator.pop(
                        context,
                        'data_visita:${visita['user_id']}',
                      ),
                      child: Text('Visita · ${visita['data']}'),
                    ),
                ]
              : [
                  for (var i = 1; i <= 4; i++)
                    SimpleDialogOption(
                      onPressed: () => Navigator.pop(context, 'data_visita_$i'),
                      child: Text(
                        'Visita $i — ${widget.mentoraggio['data_visita_$i'] ?? 'nessuna data'}',
                      ),
                    ),
                ],
        ),
      );
      if (campo == null || !mounted) return;
    } else if (tipo == 'studenti') {
      campo = 'data_focus_group';
    } else if (tipo == 'finale') {
      campo = 'data_incontro_finale';
    }
    final valore = campo?.startsWith('data_visita:') == true
        ? ((widget.mentoraggio['data_visita'] as List?)
              ?.whereType<Map>()
              .cast<Map<String, dynamic>>()
              .firstWhere(
                (e) => 'data_visita:${e['user_id']}' == campo,
                orElse: () => <String, dynamic>{},
              )['data']
              ?.toString())
        : campo == null
        ? null
        : widget.mentoraggio[campo]?.toString();
    final approvato = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confermare l’incontro?'),
        content: Text(
          valore == null
              ? 'Data in Italia: ${opzione['data_italiana']}. Saranno accodate le notifiche.'
              : 'La data già presente ($valore) sarà sostituita con ${opzione['data_italiana']} (data in Italia). Saranno accodate le notifiche.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Conferma'),
          ),
        ],
      ),
    );
    if (approvato != true || !mounted) return;
    await _esegui('sondaggio_conferma', {
      'p_sondaggio_id': sondaggio['id'],
      'p_opzione_id': opzione['id'],
      'p_campo': campo,
      'p_valore_atteso': valore,
    }, aggiornaMentoraggio: true);
  }

  Future<void> _annulla(Map<String, dynamic> sondaggio) async {
    final confermato = sondaggio['stato'] == 'confermato';
    final approvato = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Annullare il sondaggio?'),
        content: Text(
          confermato
              ? 'La data nel mentoraggio resterà invariata. Saranno accodate notifiche di annullamento.'
              : 'Il sondaggio non sarà più modificabile.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Indietro'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Annulla sondaggio'),
          ),
        ],
      ),
    );
    if (approvato != true || !mounted) return;
    await _esegui('sondaggio_annulla', {'p_sondaggio_id': sondaggio['id']});
  }

  List<Map<String, dynamic>> _righe(Object? valore) => (valore as List)
      .map((riga) => Map<String, dynamic>.from(riga as Map))
      .toList();

  String _data(Object? valore) {
    final data = DateTime.parse(valore.toString()).toLocal();
    String due(int n) => n.toString().padLeft(2, '0');
    return '${due(data.day)}/${due(data.month)}/${data.year} ${due(data.hour)}:${due(data.minute)}';
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Divider(height: 32),
      Text(
        'Disponibilità per gli incontri',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      Text('Orari nel fuso del dispositivo (${DateTime.now().timeZoneName}).'),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: occupato || caricamento ? null : _aggiorna,
          icon: const Icon(Icons.refresh),
          label: const Text('Aggiorna disponibilità'),
        ),
      ),
      if (widget.puoCreare && !widget.solaLettura)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: occupato ? null : _crea,
            icon: const Icon(Icons.add),
            label: const Text('Nuovo sondaggio'),
          ),
        ),
      if (errore != null)
        Text(
          errore!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      if (caricamento) const LinearProgressIndicator(),
      if (!caricamento && sondaggi.isEmpty)
        const Text('Nessun sondaggio disponibile.'),
      for (final sondaggio in sondaggi) _sondaggio(sondaggio),
    ],
  );

  Widget _sondaggio(Map<String, dynamic> sondaggio) {
    final partecipanti = _righe(sondaggio['partecipanti']);
    final opzioni = _righe(sondaggio['opzioni']);
    final stato = sondaggio['stato'].toString();
    final creatore =
        db.userIdCorrente != null &&
        sondaggio['creato_da'] == db.userIdCorrente;
    final aperto = stato == 'aperto' && !widget.solaLettura;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_tipi[sondaggio['tipo']] ?? sondaggio['tipo']} — $stato',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            for (final opzione in opzioni) ...[
              const Divider(),
              Text(
                '${_data(opzione['inizio'])} – ${_data(opzione['fine'])}'
                '${sondaggio['opzione_confermata'] == opzione['id'] ? ' · Confermata' : ''}',
              ),
              ...partecipanti.map((p) {
                final risposte = _righe(opzione['risposte']);
                final rispostePersona = risposte.where(
                  (r) => r['user_id'] == p['user_id'],
                );
                final statoRisposta = rispostePersona.isEmpty
                    ? 'non ha risposto'
                    : rispostePersona.first['disponibile'] == true
                    ? 'disponibile'
                    : 'non disponibile';
                return Text('${p['nome']}: $statoRisposta');
              }),
              if (aperto && sondaggio['puo_votare'] == true)
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: occupato
                          ? null
                          : () => _esegui('sondaggio_rispondi', {
                              'p_opzione_id': opzione['id'],
                              'p_disponibile': true,
                            }),
                      child: const Text('Disponibile'),
                    ),
                    TextButton(
                      onPressed: occupato
                          ? null
                          : () => _esegui('sondaggio_rispondi', {
                              'p_opzione_id': opzione['id'],
                              'p_disponibile': false,
                            }),
                      child: const Text('Non disponibile'),
                    ),
                  ],
                ),
              if (aperto && creatore)
                Builder(
                  builder: (context) {
                    final risposte = _righe(opzione['risposte']);
                    final tuttiDisponibili =
                        partecipanti.isNotEmpty &&
                        partecipanti.every(
                          (p) => risposte.any(
                            (r) =>
                                r['user_id'] == p['user_id'] &&
                                r['disponibile'] == true,
                          ),
                        );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextButton(
                          onPressed: occupato || !tuttiDisponibili
                              ? null
                              : () => _conferma(sondaggio, opzione),
                          child: const Text('Conferma questa data'),
                        ),
                        if (!tuttiDisponibili)
                          const Text(
                            'Per confermare devono essere tutti disponibili.',
                          ),
                      ],
                    );
                  },
                ),
            ],
            if (aperto && creatore)
              TextButton.icon(
                onPressed: occupato
                    ? null
                    : () => _aggiungi(sondaggio['id'].toString()),
                icon: const Icon(Icons.add),
                label: const Text('Aggiungi data'),
              ),
            if (!widget.solaLettura && creatore && stato != 'annullato')
              TextButton(
                onPressed: occupato ? null : () => _annulla(sondaggio),
                child: const Text('Annulla sondaggio'),
              ),
          ],
        ),
      ),
    );
  }
}
