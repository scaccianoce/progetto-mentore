import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('la vista espone quattro mentori e mantiene le date come date', () {
    final sql = File(
      'supabase/sql/33_vista_mentoraggi_notifiche.sql',
    ).readAsStringSync();

    expect(sql, contains('CREATE OR REPLACE VIEW public.vista_mentoraggi'));
    expect(sql, contains('m.data_inizio,'));
    expect(sql, contains('m.data_fine,'));
    expect(sql, contains('AS primo_mentore'));
    expect(sql, contains('AS secondo_mentore'));
    expect(sql, contains('AS terzo_mentore'));
    expect(sql, contains('AS quarto_mentore'));
  });

  test('ogni mentoraggio produce una chiave di notifica distinta', () {
    final sql = File(
      'supabase/sql/33_vista_mentoraggi_notifiche.sql',
    ).readAsStringSync();

    expect(sql, contains("nullif(p_record->>'mentoraggio_id', '')"));
    expect(
      sql,
      contains("v_regola.codice || ':' || coalesce(v_id_testo, 'record')"),
    );
  });

  test('il dialog usa soltanto vista_mentoraggi e inserisce i placeholder', () {
    final dart = File(
      'lib/pagine/backoffice/notifiche/notifiche_backoffice_page.dart',
    ).readAsStringSync();

    expect(dart, contains("_tabellaRegoleMentoraggi = 'vista_mentoraggi'"));
    expect(dart, contains('Reminder prima o dopo la data'));
    expect(dart, contains("'campo_riferimento_destinatari': 'mentoraggio_id'"));
    expect(dart, contains("tooltip: 'Inserisci campo'"));
  });

  test('le email consentono link http e https sanificati', () {
    final funzione = File(
      'supabase/edge-functions/notifiche/index.ts',
    ).readAsStringSync();

    expect(funzione, contains("'a',"));
    expect(funzione, contains("url.protocol !== 'https:'"));
    expect(funzione, contains('rel="noopener noreferrer"'));
    expect(funzione, contains(r"'$2 ($1)'"));
  });

  test('il backoffice invoca il nuovo orchestratore notifiche', () {
    final repository = File(
      'lib/dati/repository_notifiche.dart',
    ).readAsStringSync();

    expect(repository, contains("'notifiche'"));
    expect(repository, isNot(contains("'notifiche-invia'")));
    expect(repository, contains("'messaggio_id': messaggioId"));
  });
}
