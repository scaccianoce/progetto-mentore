import '../../../app/app_core.dart';
import '../../../dati/repository.dart';
import '../../../ui/dinamico_schema.dart';

/// Controller della pagina Database del backoffice.
///
/// E' volutamente generico: il nome della tabella arriva dalla UI costruita
/// dallo schema DB. Tutte le operazioni passano dal [DatabaseRepository].
class DatabaseBackofficeController {
  DatabaseBackofficeController({DatabaseRepository? database})
    : db = database ?? DatabaseRepository();

  static const String _funzioneAdmin = 'backoffice-user-admin';

  final DatabaseRepository db;

  Set<String>? _tabelleAmmesse;

  Future<bool> tabellaAmmessa(String tabella) async {
    _tabelleAmmesse ??= await caricaTabelleAmmesse();
    return _tabelleAmmesse!.contains(tabella);
  }

  Future<Set<String>> caricaTabelleAmmesse() async {
    final raw = await db.rpc('app_database_tabelle_ammesse');
    if (raw is! List) return <String>{};
    return raw
        .whereType<Map>()
        .map((riga) => riga['nome']?.toString())
        .whereType<String>()
        .toSet();
  }

  /// Ricarica lo schema ignorando la cache.
  Future<SchemaDatabase> caricaSchema() =>
      SchemaDatabase.carica(database: db, forzaAggiornamento: true);

  /// Restituisce i nomi delle sole tabelle base.
  Future<Set<String>?> caricaTabelleBase() async {
    try {
      final risposta = await db.rpc('app_database_base_tables');

      if (risposta is! List) return null;

      return risposta
          .map((e) => e is Map ? e['name'] : e)
          .where((e) => e != null)
          .map((e) => e.toString())
          .toSet();
    } catch (_) {
      return null;
    }
  }

  /// Carica al massimo 500 record dalla tabella indicata.
  Future<List<Map<String, dynamic>>> caricaTabella(String tabella) async {
    if (!await tabellaAmmessa(tabella)) {
      throw const AppException('Tabella non autorizzata.');
    }
    return db.tabella(tabella).elenco(limite: 500);
  }

  /// Inserisce un record nella tabella indicata.
  Future<void> inserisci(String tabella, Map<String, dynamic> valori) async {
    if (!await tabellaAmmessa(tabella)) {
      throw const AppException('Tabella non autorizzata.');
    }
    await db.rpc(
      'app_database_inserisci',
      parametri: <String, dynamic>{'p_tabella': tabella, 'p_valori': valori},
    );
  }

  /// Aggiorna il record identificato dalla chiave primaria.
  Future<void> aggiorna(
    String tabella,
    Map<String, dynamic> valori,
    Map<String, dynamic> chiave,
  ) async {
    if (!await tabellaAmmessa(tabella)) {
      throw const AppException('Tabella non autorizzata.');
    }
    await db.rpc(
      'app_database_aggiorna',
      parametri: <String, dynamic>{
        'p_tabella': tabella,
        'p_valori': valori,
        'p_chiave': chiave,
      },
    );
  }

  /// Elimina il record identificato dalla chiave primaria.
  Future<void> elimina(String tabella, Map<String, dynamic> chiave) async {
    if (!await tabellaAmmessa(tabella)) {
      throw const AppException('Tabella non autorizzata.');
    }
    await db.rpc(
      'app_database_elimina',
      parametri: <String, dynamic>{'p_tabella': tabella, 'p_chiave': chiave},
    );
  }

  /// Invoca la Edge Function amministrativa per `auth.users`.
  Future<Map<String, dynamic>> invocaUserAdmin(
    Map<String, dynamic> corpo,
  ) async {
    final raw = await db.invocaFunzione(_funzioneAdmin, corpo: corpo);

    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }

    return <String, dynamic>{};
  }
}
