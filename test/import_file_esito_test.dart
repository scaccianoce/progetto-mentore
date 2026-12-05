import 'package:flutter_test/flutter_test.dart';

import 'package:prog_mentore/supporto/import_file_esito.dart';

void main() {
  test('riepiloga righe create ed errori parziali', () {
    final messaggio = riepilogoImportFile(<String, dynamic>{
      'totale': 4,
      'creati': 2,
      'errori': 2,
      'dettagli': <Map<String, dynamic>>[
        <String, dynamic>{'riga': 2, 'stato': 'creato'},
        <String, dynamic>{
          'riga': 3,
          'stato': 'errore',
          'errore': 'Email mancante.',
        },
        <String, dynamic>{'riga': 4, 'stato': 'creato'},
        <String, dynamic>{
          'riga': 5,
          'stato': 'errore',
          'errore': 'Nome mancante.',
        },
      ],
    });

    expect(messaggio, contains('2 di 4 righe create, 2 errori'));
    expect(messaggio, contains('riga 3: Email mancante.'));
    expect(messaggio, contains('riga 5: Nome mancante.'));
  });

  test('rifiuta una risposta senza conteggi validi', () {
    expect(
      () => riepilogoImportFile(<String, dynamic>{}),
      throwsA(isA<FormatException>()),
    );
  });
}
