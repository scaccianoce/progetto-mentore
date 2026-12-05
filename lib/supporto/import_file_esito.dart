String riepilogoImportFile(Object? risposta) {
  if (risposta is! Map) {
    throw const FormatException(
      'La funzione import-file ha restituito una risposta non valida.',
    );
  }

  final dati = Map<String, dynamic>.from(risposta);
  final totale = _interoRichiesto(dati, 'totale');
  final creati = _interoRichiesto(dati, 'creati');
  final errori = _interoRichiesto(dati, 'errori');
  final rawDettagli = dati['dettagli'];

  if (rawDettagli is! List) {
    throw const FormatException(
      'La risposta di import-file non contiene i dettagli delle righe.',
    );
  }

  final righeErrore = rawDettagli
      .whereType<Map>()
      .where((riga) => riga['stato'] == 'errore')
      .take(3)
      .map((riga) {
        final numero = riga['riga']?.toString() ?? '?';
        final messaggio = riga['errore']?.toString() ?? 'Errore non specificato';
        return 'riga $numero: $messaggio';
      })
      .toList(growable: false);

  final riepilogo = 'Importazione completata: $creati di $totale righe create, '
      '$errori errori.';
  if (righeErrore.isEmpty) return riepilogo;

  final altreRighe = errori - righeErrore.length;
  final altre = altreRighe > 0 ? ' (+ $altreRighe altri errori)' : '';
  return '$riepilogo ${righeErrore.join('; ')}$altre';
}

int _interoRichiesto(Map<String, dynamic> dati, String campo) {
  final valore = dati[campo];
  if (valore is num) return valore.toInt();
  throw FormatException(
    'La risposta di import-file non contiene il campo numerico "$campo".',
  );
}
