import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prog_mentore/dati/repository_database.dart';
import 'package:prog_mentore/ui/sondaggi_mentoraggio_card.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _DatabaseFake extends DatabaseRepository {
  _DatabaseFake(this.sondaggio)
    : super(
        client: SupabaseClient(
          'https://example.supabase.co',
          'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );

  final Map<String, dynamic> sondaggio;
  final calls = <(String, Map<String, dynamic>)>[];

  @override
  String? get userIdCorrente => 'mentore';

  @override
  Future<List<Map<String, dynamic>>> rpcElenco(
    String nome, {
    Map<String, dynamic> parametri = const {},
  }) async => [sondaggio];

  @override
  Future<dynamic> rpc(
    String nome, {
    Map<String, dynamic> parametri = const {},
  }) async {
    calls.add((nome, parametri));
  }
}

Map<String, dynamic> _sondaggio({String stato = 'aperto'}) => {
  'id': 'sondaggio',
  'tipo': 'visita',
  'stato': stato,
  'creato_da': 'mentore',
  'puo_votare': true,
  'partecipanti': [
    {'user_id': 'mentore', 'nome': 'Mentore'},
  ],
  'opzioni': [
    {
      'id': 'opzione',
      'inizio': '2030-01-01T10:00:00Z',
      'fine': '2030-01-01T11:00:00Z',
      'data_italiana': '2030-01-01',
      'risposte': [
        {'user_id': 'mentore', 'disponibile': true},
      ],
    },
  ],
};

Future<void> _mostra(
  WidgetTester tester,
  _DatabaseFake db, {
  bool solaLettura = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SondaggiMentoraggioCard(
            mentoraggio: {'id': 'mentoraggio', 'data_visita_2': '2029-01-02'},
            puoCreare: true,
            solaLettura: solaLettura,
            onAggiornato: () async {},
            database: db,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('la conferma di una visita occupata richiede autorizzazione', (
    tester,
  ) async {
    final db = _DatabaseFake(_sondaggio());
    await _mostra(tester, db);
    await tester.tap(find.text('Conferma questa data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Visita 2 — 2029-01-02'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2029-01-02'), findsOneWidget);
    expect(db.calls, isEmpty);
    await tester.tap(find.text('Conferma'));
    await tester.pumpAndSettle();
    expect(db.calls.single.$1, 'sondaggio_conferma');
    expect(db.calls.single.$2['p_campo'], 'data_visita_2');
    expect(db.calls.single.$2['p_valore_atteso'], '2029-01-02');
  });

  testWidgets('annullare un sondaggio confermato avvisa che la data rimane', (
    tester,
  ) async {
    final db = _DatabaseFake(_sondaggio(stato: 'confermato'));
    await _mostra(tester, db);
    await tester.tap(find.text('Annulla sondaggio'));
    await tester.pumpAndSettle();
    expect(find.textContaining('resterà invariata'), findsOneWidget);
    await tester.tap(find.text('Annulla sondaggio').last);
    await tester.pumpAndSettle();
    expect(db.calls.single.$1, 'sondaggio_annulla');
  });

  testWidgets('il mentoraggio storico non permette modifiche', (tester) async {
    final db = _DatabaseFake(_sondaggio());
    await _mostra(tester, db, solaLettura: true);
    expect(find.text('Nuovo sondaggio'), findsNothing);
    expect(find.text('Disponibile'), findsNothing);
    expect(find.text('Conferma questa data'), findsNothing);
  });

  testWidgets('non si può confermare se manca una disponibilità', (
    tester,
  ) async {
    final poll = _sondaggio();
    (poll['partecipanti'] as List).add({
      'user_id': 'altro',
      'nome': 'Altro mentore',
    });
    final db = _DatabaseFake(poll);
    await _mostra(tester, db);
    final pulsante = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Conferma questa data'),
    );
    expect(pulsante.onPressed, isNull);
    expect(
      find.text('Per confermare devono essere tutti disponibili.'),
      findsOneWidget,
    );
  });
}
