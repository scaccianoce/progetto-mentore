import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/app_core.dart';
import '../../../app/app_session_controller.dart';
import '../../../supporto/utilita.dart';
import 'anni_accademici_backoffice_controller.dart';

/// Sintesi annuale calcolata direttamente dalle tabelle reali del DB.
/// Non richiede view/materialized view/RPC di riepilogo.
class AnniAccademiciBackofficePage extends StatefulWidget {
  const AnniAccademiciBackofficePage({super.key, required this.sessione});

  final SessioneController sessione;
    

  @override
  State<AnniAccademiciBackofficePage> createState() =>
      _AnniAccademiciBackofficePageState();
}

/// Stato interno della pagina; coordina rendering e interazioni della UI.
class _AnniAccademiciBackofficePageState
    extends State<AnniAccademiciBackofficePage> {
  late final AnniAccademiciBackofficeController controller;
  
  final ScrollController _scrollOrizzontale = ScrollController();
  final Set<String> _anniSelezionati = <String>{};

  /// Inizializza lo stato della pagina e avvia le operazioni iniziali necessarie.
  @override
  void initState() {
    super.initState();
    controller = AnniAccademiciBackofficeController(widget.sessione)
      ..carica();
  }

  /// Rilascia listener e controller associati allo stato della pagina.
  @override
  void dispose() {
    controller.dispose();
    _scrollOrizzontale.dispose();
    super.dispose();
  }

  /// Costruisce l’interfaccia grafica di questo componente.
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: controller,
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Sintesi anni accademici',
                  style: Theme.of(context).textTheme.titleLarge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: 'Aggiorna',
                onPressed: controller.caricamento
                    ? null
                    : controller.carica,
                icon: const Icon(Icons.refresh),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: Size.zero,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => _nuovoAnno(context),
                icon: const Icon(Icons.add),
                label: const Text('Nuovo anno'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _anniSelezionati.isEmpty
                    ? null
                    : () => _esportaAnniSelezionatiCsv(context),
                icon: const Icon(Icons.download_for_offline_outlined),
                label: Text(
                  _anniSelezionati.isEmpty
                      ? 'Esporta selezionati'
                      : 'Esporta selezionati (${_anniSelezionati.length})',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (controller.caricamento) const LinearProgressIndicator(),
          if (controller.errore != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(controller.errore!),
            ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.vertical,
              child: Scrollbar(
                controller: _scrollOrizzontale,
                thumbVisibility: true,
                trackVisibility: true,
                scrollbarOrientation: ScrollbarOrientation.bottom,
                child: SingleChildScrollView(
                  controller: _scrollOrizzontale,
                  scrollDirection: Axis.horizontal,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Anno')),
                        DataColumn(label: Text('Stato')),
                        DataColumn(label: Text('Partecipanti'), numeric: true),
                        DataColumn(label: Text('Da confermare'), numeric: true),
                        DataColumn(label: Text('Confermati'), numeric: true),
                        DataColumn(label: Text('Rinunce'), numeric: true),
                        DataColumn(label: Text('Insegnamenti'), numeric: true),
                        DataColumn(
                          label: Text('Insegnamenti mentorati'),
                          numeric: true,
                        ),
                        DataColumn(label: Text('Conclusi'), numeric: true),
                        DataColumn(label: Text('Eventi'), numeric: true),
                        DataColumn(label: Text('Iscrizioni eventi'), numeric: true),
                        DataColumn(label: Text('Presenze eventi'), numeric: true),
                        DataColumn(
                          label: Text('Media presenze/evento'),
                          numeric: true,
                        ),
                        DataColumn(
                          label: Text('House of Mentore'),
                          numeric: true,
                        ),
                        DataColumn(label: Text('Iscrizioni HoM'), numeric: true),
                        DataColumn(label: Text('Presenze HoM'), numeric: true),
                        DataColumn(
                          label: Text('Media presenze/HoM'),
                          numeric: true,
                        ),
                        DataColumn(label: Text('Azioni'),numeric: false),
                      ],
                      rows: [
                        for (final anno in controller.anni)
                          _rigaAnno(context, anno),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
        ),
      );

  /// Costruisce la riga relativa a anno.
  DataRow _rigaAnno(BuildContext context, Map<String, dynamic> anno) {
    final codice = anno['codice']?.toString() ?? '';
    final r = controller.riepiloghi[codice] ?? RiepilogoAnnoAccademico.vuoto(codice);
    final selezionato = _anniSelezionati.contains(codice);
    return DataRow(
      selected: selezionato,
      onSelectChanged: (valore) {
        if (codice.isEmpty) return;
        setState(() {
          if (valore == true) {
            _anniSelezionati.add(codice);
            return;
          }
          _anniSelezionati.remove(codice);
        });
      },
      cells: [
      DataCell(Row(children: [
        if (_annoCorrente(anno))
          const Padding(
            padding: EdgeInsets.only(right: 6),
            child: Icon(Icons.check_circle, size: 18),
          ),
        Text(codice),
      ])),
      DataCell(_chipStatoAnno(anno)),
      DataCell(Text('${r.partecipanti}')),
      DataCell(Text('${r.daConfermare}')),
      DataCell(Text('${r.confermati}')),
      DataCell(Text('${r.rinunce}')),
      DataCell(Text('${r.insegnamenti}')),
      DataCell(Text('${r.insegnamentiMentorati}')),
      DataCell(Text('${r.mentoraggiConclusi}')),
      DataCell(Text('${r.eventi}')),
      DataCell(Text('${r.iscrizioniEventi}')),
      DataCell(Text('${r.presenzeEventi}')),
      DataCell(Text(r.mediaPresenzeEventi.toStringAsFixed(1))),
      DataCell(Text('${r.houseOfMentore}')),
      DataCell(Text('${r.iscrizioniHom}')),
      DataCell(Text('${r.presenzeHom}')),
      DataCell(Text(r.mediaPresenzeHom.toStringAsFixed(1))),
      DataCell(
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Scarica CSV utenti attivi dell\'anno',
              onPressed: () => _esportaUtentiAnnoCsv(context, codice),
              icon: const Icon(Icons.download_outlined),
            ),
            IconButton(
              tooltip: 'Esporta tabelle CSV grezze',
              onPressed: () => _esportaAnno(context, codice),
              icon: const Icon(Icons.table_view_outlined),
            ),
            if (_statoAnno(anno) == 'preparazione')
              IconButton(
                tooltip: 'Genera richieste di conferma dai partecipanti dell’anno attivo',
                onPressed: () => _generaRichieste(context, codice),
                icon: const Icon(Icons.how_to_reg_outlined),
              ),
            PopupMenuButton<String>(
              tooltip: 'Cambia stato anno',
              onSelected: (stato) => _impostaStatoAnno(context, codice, stato),
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: 'preparazione',
                  child: Text('Imposta in preparazione'),
                ),
                PopupMenuItem(
                  value: 'attivo',
                  child: Text('Imposta attivo'),
                ),
                PopupMenuItem(
                  value: 'chiuso',
                  child: Text('Chiudi anno'),
                ),
              ],
            ),
          ],
        ),
      ),

    ],

    );
  }

  Future<void> _esportaUtentiAnnoCsv(BuildContext context, String anno) async {
    try {
      final righe = await _righeCsvUtentiAttiviAnno(anno);
      if (!context.mounted) return;

      if (righe.isEmpty) {
        _messaggio(
          context,
          'Nessun utente attivo trovato per l’anno $anno.',
        );
        return;
      }

      final csv = _csvUtenti(
        righe,
        includiAnno: false,
      );

      final percorso = await FilePicker.saveFile(
        dialogTitle: 'Salva CSV utenti attivi · $anno',
        fileName: 'utenti_attivi_${nomeFileSicuro(anno, consentiPunto: false)}.csv',
        bytes: Uint8List.fromList(utf8.encode(csv)),
        type: FileType.custom,
        allowedExtensions: const <String>['csv'],
      );

      if (!context.mounted) return;
      if (percorso == null) {
        _messaggio(context, 'Esportazione annullata.');
        return;
      }

      _messaggio(
        context,
        'CSV utenti attivi esportato: ${righe.length} righe.',
      );
    } catch (e) {
      if (!context.mounted) return;
      final eccezione = AppErrorMapper.converti(
        e,
        messaggioGenerico: 'Impossibile esportare il CSV utenti attivi.',
      );
      _messaggio(context, eccezione.messaggio);
    }
  }

  Future<void> _esportaAnniSelezionatiCsv(BuildContext context) async {
    final anni = _anniSelezionati.toList(growable: false)..sort();
    if (anni.isEmpty) return;

    try {
      final tutteLeRighe = <_RigaCsvUtenteAnno>[];
      for (final anno in anni) {
        final righe = await _righeCsvUtentiAttiviAnno(anno);
        tutteLeRighe.addAll(righe);
      }

      if (!context.mounted) return;

      if (tutteLeRighe.isEmpty) {
        _messaggio(context, 'Nessun utente attivo trovato negli anni selezionati.');
        return;
      }

      final csv = _csvUtenti(
        tutteLeRighe,
        includiAnno: true,
      );

      final nomeAnni = nomeFileSicuro(
        anni.join('_'),
        consentiPunto: false,
      );

      final percorso = await FilePicker.saveFile(
        dialogTitle: 'Salva CSV utenti attivi (anni selezionati)',
        fileName: 'utenti_attivi_${nomeAnni.isEmpty ? 'selezionati' : nomeAnni}.csv',
        bytes: Uint8List.fromList(utf8.encode(csv)),
        type: FileType.custom,
        allowedExtensions: const <String>['csv'],
      );

      if (!context.mounted) return;
      if (percorso == null) {
        _messaggio(context, 'Esportazione annullata.');
        return;
      }

      _messaggio(
        context,
        'CSV multi-anno esportato: ${tutteLeRighe.length} righe.',
      );
    } catch (e) {
      if (!context.mounted) return;
      final eccezione = AppErrorMapper.converti(
        e,
        messaggioGenerico: 'Impossibile esportare il CSV multi-anno.',
      );
      _messaggio(context, eccezione.messaggio);
    }
  }

  Future<List<_RigaCsvUtenteAnno>> _righeCsvUtentiAttiviAnno(String anno) async {
    final dati = await controller.caricaDatiAnno(anno);

    final insegnamentiPerId = <String, Map<String, dynamic>>{
      for (final insegnamento in dati.insegnamenti)
        if (_testo(insegnamento['id']).isNotEmpty)
          _testo(insegnamento['id']): insegnamento,
    };

    final anagraficaPerId = <String, Map<String, dynamic>>{
      for (final anagrafica in dati.anagrafiche)
        if (_testo(anagrafica['user_id']).isNotEmpty)
          _testo(anagrafica['user_id']): anagrafica,
    };

    final riservataPerId = <String, Map<String, dynamic>>{
      for (final riservata in dati.riservati)
        if (_testo(riservata['user_id']).isNotEmpty)
          _testo(riservata['user_id']): riservata,
    };

    final partecipazioneAnnualePerUtente = <String, Map<String, dynamic>>{
      for (final partecipazione in dati.partecipazioniAnnuali)
        if (_testo(partecipazione['user_id']).isNotEmpty)
          _testo(partecipazione['user_id']): partecipazione,
    };

    final teamPerMentoraggio = <String, List<Map<String, dynamic>>>{};
    for (final assegnazione in dati.assegnazioni) {
      final mentoraggioId = _testo(assegnazione['mentoraggio_id']);
      if (mentoraggioId.isEmpty) continue;
      teamPerMentoraggio.putIfAbsent(mentoraggioId, () => <Map<String, dynamic>>[]).add(assegnazione);
    }

    final risultato = <_RigaCsvUtenteAnno>[];

    for (final mentoraggio in dati.mentoraggi) {
      final insegnamento = insegnamentiPerId[_testo(mentoraggio['insegnamento_id'])];
      if (insegnamento == null) continue;

      final userId = _testo(insegnamento['docente_id']);
      if (userId.isEmpty) continue;

      if (!_utenteAttivoAnno(
        userId: userId,
        riservataPerId: riservataPerId,
        partecipazioneAnnualePerUtente: partecipazioneAnnualePerUtente,
      )) {
        continue;
      }

      final mentee = anagraficaPerId[userId] ?? const <String, dynamic>{};

      final team = List<Map<String, dynamic>>.from(
        teamPerMentoraggio[_testo(mentoraggio['id'])] ?? const <Map<String, dynamic>>[],
      )..sort((a, b) => _ordinaAssegnazioni(
            a,
            b,
            anagraficaPerId,
          ));

      final mentori = team
          .where((m) => _testo(m['tipo']).toLowerCase() != 'senior')
          .toList(growable: false);

      final senior = team
          .where((m) => _testo(m['tipo']).toLowerCase() == 'senior')
          .toList(growable: false);

      String nomePersona(Map<String, dynamic>? assegnazione) {
        if (assegnazione == null) return '';
        final persona = anagraficaPerId[_testo(assegnazione['mentore_id'])];
        if (persona == null) return '';
        return _nomeCompleto(persona);
      }

      risultato.add(
        _RigaCsvUtenteAnno(
          anno: anno,
          mentee: mentee,
          insegnamento: insegnamento,
          mentoraggio: mentoraggio,
          primoMentore: nomePersona(mentori.isEmpty ? null : mentori.first),
          secondoMentore: nomePersona(mentori.length > 1 ? mentori[1] : null),
          seniorSupporto: senior
              .map((assegnazione) => nomePersona(assegnazione))
              .where((nome) => nome.isNotEmpty)
              .join(' | '),
        ),
      );
    }

    risultato.sort((a, b) {
      final cognome = _testo(a.mentee['cognome']).compareTo(_testo(b.mentee['cognome']));
      if (cognome != 0) return cognome;
      final nome = _testo(a.mentee['nome']).compareTo(_testo(b.mentee['nome']));
      if (nome != 0) return nome;
      return _testo(a.insegnamento['insegnamento']).compareTo(_testo(b.insegnamento['insegnamento']));
    });

    return risultato;
  }

  bool _utenteAttivoAnno({
    required String userId,
    required Map<String, Map<String, dynamic>> riservataPerId,
    required Map<String, Map<String, dynamic>> partecipazioneAnnualePerUtente,
  }) {
    final riservata = riservataPerId[userId];
    final attivoAnagrafica = riservata == null ? true : riservata['attivo'] == true;

    final partecipazione = partecipazioneAnnualePerUtente[userId];
    final stato = _testo(partecipazione?['stato']).toLowerCase();
    final attivoAnno = stato.isEmpty || stato != 'rinuncia';

    return attivoAnagrafica && attivoAnno;
  }

  /// Esporta anno.
  Future<void> _esportaAnno(BuildContext context, String anno) async {
    try {
      final tabelle = await _datiGrezziAnno(anno);
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('CSV · $anno'),
          content: SizedBox(
            width: 650,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Ogni esportazione contiene i valori grezzi letti direttamente dalla tabella DB. '
                    'Il pulsante copia il CSV negli appunti; il salvataggio file multipiattaforma verra collegato al progetto completo/pubspec.',
                  ),
                  const SizedBox(height: 12),
                  for (final voce in tabelle.entries)
                    ListTile(
                      title: Text('${voce.key}.csv'),
                      subtitle: Text('${voce.value.length} righe'),
                      trailing: IconButton(
                        tooltip: 'Copia CSV',
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: _csv(voce.value)),
                          );
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('${voce.key}.csv copiato negli appunti.')),
                          );
                        },
                        icon: const Icon(Icons.copy_outlined),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Chiudi'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      final eccezione = AppErrorMapper.converti(
        e,
        messaggioGenerico: 'Impossibile esportare i dati.',
      );
      _messaggio(context, eccezione.messaggio);
    }
  }

  Future<Map<String, List<Map<String, dynamic>>>> _datiGrezziAnno(
    String anno,
  ) async {
    final rigaAnno = await controller.caricaRigaAnno(anno);

    // Tutte le relazioni annuali partono da mentoraggi.anno_accademico.
    // Non viene mai interrogato insegnamenti.anno_accademico, colonna che
    // nella nuova struttura non esiste piu.
    final dati = await controller.caricaDatiAnno(anno);

    return dati.esportazione(rigaAnno: rigaAnno);
  }

  /// Imposta stato anno.
  Future<void> _impostaStatoAnno(
    BuildContext context,
    String codice,
    String stato,
  ) async {
    final errore = await controller.impostaStatoAnno(codice, stato);
    if (!context.mounted) return;
    _messaggio(context, errore);
  }

  /// Genera richieste.
  Future<void> _generaRichieste(
    BuildContext context,
    String annoDestinazione,
  ) async {
    final annoSorgente = controller.annoAttivo;
    final conferma = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Generare le richieste di partecipazione?'),
            content: Text(
              'Verranno predisposte le richieste per $annoDestinazione '
              'partendo dai partecipanti dell’anno '
              '${annoSorgente ?? 'attivo'}. Le righe già presenti non verranno duplicate.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Annulla'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Genera'),
              ),
            ],
          ),
        ) ??
        false;
    if (!conferma) return;

    final errore = await controller.generaRichiestePartecipazione(
      annoDestinazione,
      annoSorgente: annoSorgente,
    );
    if (!context.mounted) return;
    _messaggio(context, errore);
  }

  /// Avvia la creazione di anno.
  Future<void> _nuovoAnno(BuildContext context) async {
    final codice = TextEditingController();
    DateTime? inizio;
    DateTime? fine;
    final salva = await showDialog<bool>(
          context: context,
          builder: (context) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
              title: const Text('Nuovo anno accademico'),
              content: SizedBox(
                width: 480,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: codice,
                      decoration: const InputDecoration(labelText: 'Codice (es. 2026-27)'),
                    ),
                    _rigaData(context, etichetta: 'Data inizio', valore: inizio,
                        onChanged: (v) => setDialogState(() => inizio = v)),
                    _rigaData(context, etichetta: 'Data fine', valore: fine,
                        onChanged: (v) => setDialogState(() => fine = v)),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Crea')),
              ],
            ),
          ),
        ) ??
        false;
    if (salva) {
      final errore = await controller.aggiungiAnno(
        codice.text,
        dataIso(inizio),
        dataIso(fine),
      );
      if (!context.mounted) {
        codice.dispose();
        return;
      }
      _messaggio(context, errore);
    }
    codice.dispose();
  }

  /// Costruisce la riga relativa a data.
  Widget _rigaData(
    BuildContext context, {
    required String etichetta,
    required DateTime? valore,
    required ValueChanged<DateTime?> onChanged,
  }) => ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(
          valore == null ? etichetta : '$etichetta: ${formattaData(valore)}',
        ),
        trailing: IconButton(
          tooltip: 'Scegli data',
          onPressed: () async {
            final scelta = await showDatePicker(
              context: context,
              initialDate: valore ?? DateTime.now(),
              firstDate: DateTime(2000),
              lastDate: DateTime(2200),
            );
            if (scelta != null) onChanged(scelta);
          },
          icon: const Icon(Icons.calendar_month_outlined),
        ),
      );
}

/// Gestisce l’operazione interna “stato anno” della pagina.
String _statoAnno(Map<String, dynamic> anno) {
  final stato = anno['stato']?.toString();
  if (stato != null && stato.isNotEmpty) return stato;
  return _annoCorrente(anno) ? 'attivo' : 'chiuso';
}

/// Gestisce l’operazione interna “chip stato anno” della pagina.
Widget _chipStatoAnno(Map<String, dynamic> anno) {
  final stato = _statoAnno(anno);
  final etichetta = switch (stato) {
    'preparazione' => 'Preparazione',
    'attivo' => 'Attivo',
    'chiuso' => 'Chiuso',
    _ => stato,
  };
  return Chip(label: Text(etichetta));
}

/// Gestisce l’operazione interna “anno corrente” della pagina.
bool _annoCorrente(Map<String, dynamic> anno) {
  final valore = anno['corrente'];

  if (valore == true) return true;
  if (valore == false || valore == null) return false;

  final testo = valore.toString().trim().toLowerCase();

  return testo == 'true' ||
      testo == 't' ||
      testo == '1' ||
      testo == 'yes';
}

/// Gestisce l’operazione interna “csv” della pagina.
String _csv(List<Map<String, dynamic>> righe) {
  if (righe.isEmpty) return '';
  final intestazioni = <String>[];
  for (final riga in righe) {
    for (final chiave in riga.keys) {
      if (!intestazioni.contains(chiave)) intestazioni.add(chiave);
    }
  }
  final buffer = StringBuffer()..writeln(intestazioni.map(campoCsv).join(','));
  for (final riga in righe) {
    buffer.writeln(intestazioni.map((c) => campoCsv(riga[c])).join(','));
  }
  return buffer.toString();
}

String _csvUtenti(
  List<_RigaCsvUtenteAnno> righe, {
  required bool includiAnno,
}) {
  final colonne = <_ColonnaCsvUtente>[
    if (includiAnno)
      const _ColonnaCsvUtente(
        intestazione: 'Anno accademico',
        estrai: _estraiAnnoAccademico,
      ),
    ..._colonneCsvUtenti,
  ];

  final buffer = StringBuffer()
    ..writeln(colonne.map((colonna) => campoCsv(colonna.intestazione)).join(','));

  for (final riga in righe) {
    buffer.writeln(
      colonne
          .map((colonna) => campoCsv(colonna.estrai(riga)))
          .join(','),
    );
  }

  return buffer.toString();
}

String _estraiAnnoAccademico(_RigaCsvUtenteAnno riga) => riga.anno;

List<_ColonnaCsvUtente> get _colonneCsvUtenti => const <_ColonnaCsvUtente>[
      _ColonnaCsvUtente(
        intestazione: 'email',
        estrai: _estraiEmail,
      ),
      _ColonnaCsvUtente(
        intestazione: 'Cognome',
        estrai: _estraiCognome,
      ),
      _ColonnaCsvUtente(
        intestazione: 'Nome',
        estrai: _estraiNome,
      ),
      _ColonnaCsvUtente(
        intestazione: 'semestre del corso',
        estrai: _estraiSemestre,
      ),
      _ColonnaCsvUtente(
        intestazione: 'cellulare',
        estrai: _estraiCellulare,
      ),
      _ColonnaCsvUtente(
        intestazione: 'primo mentore (Cognome e Nome)',
        estrai: _estraiPrimoMentore,
      ),
      _ColonnaCsvUtente(
        intestazione: 'secondo mentore (Cognome e Nome)',
        estrai: _estraiSecondoMentore,
      ),
      _ColonnaCsvUtente(
        intestazione: 'Senior a supporto (Cognome e Nome)',
        estrai: _estraiSenior,
      ),
      _ColonnaCsvUtente(
        intestazione: 'Data prima visita',
        estrai: _estraiDataVisita1,
      ),
      _ColonnaCsvUtente(
        intestazione: 'Data seconda visita',
        estrai: _estraiDataVisita2,
      ),
      _ColonnaCsvUtente(
        intestazione: 'Data terza visita',
        estrai: _estraiDataVisita3,
      ),
      _ColonnaCsvUtente(
        intestazione: 'Data quarta visita',
        estrai: _estraiDataVisita4,
      ),
      _ColonnaCsvUtente(
        intestazione: 'Data incontro studenti',
        estrai: _estraiDataFocusGroup,
      ),
      _ColonnaCsvUtente(
        intestazione: 'Data incontro finale con mentee',
        estrai: _estraiDataIncontroFinale,
      ),
      _ColonnaCsvUtente(
        intestazione: 'Data invio scheda riassuntiva a mentore senior/comitato organizzatore',
        estrai: _estraiDataInvioScheda,
      ),
      _ColonnaCsvUtente(
        intestazione: 'data inizio del corso',
        estrai: _estraiDataInizio,
      ),
      _ColonnaCsvUtente(
        intestazione: 'data fine del corso',
        estrai: _estraiDataFine,
      ),
      _ColonnaCsvUtente(
        intestazione: 'Nome insegnamento',
        estrai: _estraiNomeInsegnamento,
      ),
      _ColonnaCsvUtente(
        intestazione: 'Nome del Corso di Studi',
        estrai: _estraiCorsoDiStudi,
      ),
      _ColonnaCsvUtente(
        intestazione: 'Sede',
        estrai: _estraiSede,
      ),
      _ColonnaCsvUtente(
        intestazione: 'Giorni orario lezioni',
        estrai: _estraiGiorniOrario,
      ),
      _ColonnaCsvUtente(
        intestazione: 'Numero approssimativo di studenti attesi',
        estrai: _estraiNumeroStudenti,
      ),
      _ColonnaCsvUtente(
        intestazione: 'Note',
        estrai: _estraiNote,
      ),
      _ColonnaCsvUtente(
        intestazione: 'link questionario',
        estrai: _estraiLinkQuestionario,
      ),
      _ColonnaCsvUtente(
        intestazione: 'Azioni di miglioramento',
        estrai: _estraiAzioniMiglioramento,
      ),
    ];

String _estraiEmail(_RigaCsvUtenteAnno r) => _testo(r.mentee['email_unipa']);
String _estraiCognome(_RigaCsvUtenteAnno r) => _testo(r.mentee['cognome']);
String _estraiNome(_RigaCsvUtenteAnno r) => _testo(r.mentee['nome']);
String _estraiSemestre(_RigaCsvUtenteAnno r) => _testo(r.insegnamento['semestre']);
String _estraiCellulare(_RigaCsvUtenteAnno r) => _testo(r.mentee['cellulare']);
String _estraiPrimoMentore(_RigaCsvUtenteAnno r) => r.primoMentore;
String _estraiSecondoMentore(_RigaCsvUtenteAnno r) => r.secondoMentore;
String _estraiSenior(_RigaCsvUtenteAnno r) => r.seniorSupporto;
String _estraiDataVisita1(_RigaCsvUtenteAnno r) => _testo(r.mentoraggio['data_visita_1']);
String _estraiDataVisita2(_RigaCsvUtenteAnno r) => _testo(r.mentoraggio['data_visita_2']);
String _estraiDataVisita3(_RigaCsvUtenteAnno r) => _testo(r.mentoraggio['data_visita_3']);
String _estraiDataVisita4(_RigaCsvUtenteAnno r) => _testo(r.mentoraggio['data_visita_4']);
String _estraiDataFocusGroup(_RigaCsvUtenteAnno r) => _testo(r.mentoraggio['data_focus_group']);
String _estraiDataIncontroFinale(_RigaCsvUtenteAnno r) => _testo(r.mentoraggio['data_incontro_finale']);
String _estraiDataInvioScheda(_RigaCsvUtenteAnno r) => _testo(r.mentoraggio['data_invio_scheda']);
String _estraiDataInizio(_RigaCsvUtenteAnno r) => _testo(r.mentoraggio['data_inizio']);
String _estraiDataFine(_RigaCsvUtenteAnno r) => _testo(r.mentoraggio['data_fine']);
String _estraiNomeInsegnamento(_RigaCsvUtenteAnno r) => _testo(r.insegnamento['insegnamento']);
String _estraiCorsoDiStudi(_RigaCsvUtenteAnno r) => _testo(r.insegnamento['cds']);
String _estraiSede(_RigaCsvUtenteAnno r) => _testo(r.mentoraggio['sede']);
String _estraiGiorniOrario(_RigaCsvUtenteAnno r) => _testo(r.mentoraggio['giorni_orari_lezioni']);
String _estraiNumeroStudenti(_RigaCsvUtenteAnno r) => _testo(r.mentoraggio['numero_studenti']);
String _estraiNote(_RigaCsvUtenteAnno r) => _testo(r.mentoraggio['note']);
String _estraiLinkQuestionario(_RigaCsvUtenteAnno r) => _testo(r.mentoraggio['link_questionario']);
String _estraiAzioniMiglioramento(_RigaCsvUtenteAnno r) => _testo(r.mentoraggio['azioni_miglioramento']);

int _ordinaAssegnazioni(
  Map<String, dynamic> a,
  Map<String, dynamic> b,
  Map<String, Map<String, dynamic>> anagraficaPerId,
) {
  final seniorA = _testo(a['tipo']).toLowerCase() == 'senior';
  final seniorB = _testo(b['tipo']).toLowerCase() == 'senior';
  if (seniorA != seniorB) return seniorA ? 1 : -1;

  final personaA = anagraficaPerId[_testo(a['mentore_id'])] ?? const <String, dynamic>{};
  final personaB = anagraficaPerId[_testo(b['mentore_id'])] ?? const <String, dynamic>{};
  return _nomeCompleto(personaA).compareTo(_nomeCompleto(personaB));
}

String _nomeCompleto(Map<String, dynamic> persona) {
  final cognome = _testo(persona['cognome']);
  final nome = _testo(persona['nome']);
  return '$cognome $nome'.trim();
}

String _testo(Object? valore) => valore?.toString().trim() ?? '';

class _RigaCsvUtenteAnno {
  const _RigaCsvUtenteAnno({
    required this.anno,
    required this.mentee,
    required this.insegnamento,
    required this.mentoraggio,
    required this.primoMentore,
    required this.secondoMentore,
    required this.seniorSupporto,
  });

  final String anno;
  final Map<String, dynamic> mentee;
  final Map<String, dynamic> insegnamento;
  final Map<String, dynamic> mentoraggio;
  final String primoMentore;
  final String secondoMentore;
  final String seniorSupporto;
}

typedef _EstrattoreColonnaCsvUtente = String Function(_RigaCsvUtenteAnno riga);

class _ColonnaCsvUtente {
  const _ColonnaCsvUtente({
    required this.intestazione,
    required this.estrai,
  });

  final String intestazione;
  final _EstrattoreColonnaCsvUtente estrai;
}

/// Gestisce l’operazione interna “messaggio” della pagina.
void _messaggio(BuildContext context, String? messaggio) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(messaggio ?? 'Operazione completata.')),
  );
}
