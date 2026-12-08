import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../app/app_core.dart';
import '../app/app_session_controller.dart';
import '../supporto/notifiche_push_service.dart';
import 'menu_controller.dart';

abstract final class MenuAzioni {
  static final Map<String, VoidCallback> primarie = <String, VoidCallback>{};
  static final Map<String, VoidCallback> secondarie = <String, VoidCallback>{};
  static final Map<String, VoidCallback> aggiornamenti =
      <String, VoidCallback>{};
}

class MenuPage extends StatefulWidget {
  const MenuPage({super.key, required this.contenuto, required this.sessione});

  final Widget contenuto;
  final SessioneController sessione;

  @override
  State<MenuPage> createState() => _MenuPageState();
}

class _MenuPageState extends State<MenuPage> with WidgetsBindingObserver {
  late final MenuNovitaController _novitaController;

  Timer? _timerNovita;

  String? _ultimoPercorsoRegistrato;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    _novitaController = MenuNovitaController(database: widget.sessione.db);

    unawaited(_novitaController.carica());

    NotifichePushService.instance.aggiornamenti.addListener(_aggiornaNovita);

    _timerNovita = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;

      unawaited(_novitaController.carica());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_novitaController.carica());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final percorsoCorrente = GoRouterState.of(context).uri.path;
    final percorsoMenu = AppMenuController.percorsoMenu(percorsoCorrente);

    if (percorsoMenu == null || percorsoMenu == _ultimoPercorsoRegistrato) {
      return;
    }

    _ultimoPercorsoRegistrato = percorsoMenu;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      unawaited(
        _novitaController
            .registraAccesso(percorsoMenu)
            .then((_) => _novitaController.carica()),
      );
    });
  }

  @override
  void dispose() {
    _timerNovita?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    NotifichePushService.instance.aggiornamenti.removeListener(_aggiornaNovita);
    _novitaController.dispose();
    super.dispose();
  }

  void _aggiornaNovita() {
    unawaited(_novitaController.carica());
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        widget.sessione,
        _novitaController,
      ]),
      builder: (BuildContext context, Widget? child) {
        final AppRole ruolo = widget.sessione.ruolo ?? AppRole.participant;
        final String percorso = GoRouterState.of(context).uri.path;
        final List<VoceMenu> voci = AppMenuController.vociPerRuolo(ruolo);

        return LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final bool desktop = constraints.maxWidth >= 900;

            if (desktop) {
              return Scaffold(
                body: SafeArea(
                  minimum: const EdgeInsets.all(12),
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 270,
                        child: _PannelloMenu(
                          voci: voci,
                          percorso: percorso,
                          sessione: widget.sessione,
                          novitaController: _novitaController,
                          chiudiPrimaDiNavigare: false,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: percorso.startsWith('/gestione/')
                            ? child!
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  SizedBox(
                                    height: 56,
                                    child: Row(
                                      children: <Widget>[
                                        Expanded(
                                          child: Text(
                                            AppMenuController.titoloPercorso(
                                              percorso,
                                              ruolo,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: _coloreNavigazione(
                                                context,
                                                percorso,
                                              ),
                                              fontSize: 22,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        ..._azioniPercorso(
                                          context,
                                          percorso: percorso,
                                          ruolo: ruolo,
                                        ),
                                      ],
                                    ),
                                  ),
                                  Expanded(child: child!),
                                ],
                              ),
                      ),
                    ],
                  ),
                ),
              );
            }

            return Scaffold(
              appBar: AppBar(
                title: Text(
                  percorso.startsWith('/gestione/')
                      ? ''
                      : AppMenuController.titoloPercorso(percorso, ruolo),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _coloreNavigazione(context, percorso),
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                actions: _azioniPercorso(
                  context,
                  percorso: percorso,
                  ruolo: ruolo,
                ),
              ),
              drawer: SafeArea(
                minimum: const EdgeInsets.fromLTRB(8, 8, 8, 12),
                child: Drawer(
                  child: _PannelloMenu(
                    voci: voci,
                    percorso: percorso,
                    sessione: widget.sessione,
                    novitaController: _novitaController,
                    chiudiPrimaDiNavigare: true,
                  ),
                ),
              ),
              body: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragEnd: (details) {
                  final velocita = details.primaryVelocity ?? 0;
                  if (velocita.abs() < 250) return;
                  _cambiaPaginaConSwipe(
                    context,
                    percorso,
                    voci,
                    avanti: velocita < 0,
                  );
                },
                child: child,
              ),
              bottomNavigationBar: _NavigazioneMobile(
                voci: voci,
                percorso: percorso,
              ),
            );
          },
        );
      },
      child: widget.contenuto,
    );
  }

  List<Widget> _azioniPercorso(
    BuildContext context, {
    required String percorso,
    required AppRole ruolo,
  }) {
    final azioni = <Widget>[];
    if (const <String>{
      '/notifiche',
      '/insegnamento',
      '/news',
      '/eventi',
      '/house-of-mentore',
      '/risorse-mentoring',
    }.contains(percorso)) {
      azioni.add(
        IconButton(
          tooltip: 'Aggiorna',
          onPressed: () {
            MenuAzioni.aggiornamenti[percorso]?.call();
            GoRouter.of(context).refresh();
          },
          icon: const Icon(Icons.refresh),
        ),
      );
    }
    if ((ruolo == AppRole.owner || ruolo == AppRole.organizer) &&
        const <String>{
          '/news',
          '/eventi',
          '/house-of-mentore',
          '/risorse-mentoring',
        }.contains(percorso)) {
      azioni.add(
        IconButton(
          tooltip: 'Nuovo',
          onPressed: () => MenuAzioni.primarie[percorso]?.call(),
          icon: const Icon(Icons.add),
        ),
      );
    }
    if (percorso == '/profilo') {
      azioni.add(
        IconButton(
          tooltip: 'Modifica password',
          onPressed: () => MenuAzioni.secondarie['/profilo/password']?.call(),
          icon: const Icon(Icons.password_outlined),
        ),
      );
      if (ruolo == AppRole.owner || ruolo == AppRole.organizer) {
        azioni.add(
          IconButton(
            tooltip: 'Modifica profilo',
            onPressed: () => MenuAzioni.secondarie['/profilo/modifica']?.call(),
            icon: const Icon(Icons.edit_outlined),
          ),
        );
      }
    }
    return azioni;
  }

  void _cambiaPaginaConSwipe(
    BuildContext context,
    String percorso,
    List<VoceMenu> voci, {
    required bool avanti,
  }) {
    const ordine = <String>[
      '/news',
      '/notifiche',
      '/mentee',
      '/mentore',
      '/eventi',
      '/house-of-mentore',
      '/contatti',
      '/risorse-mentoring',
      '/profilo',
      '/insegnamento',
    ];
    final disponibili = ordine
        .where((voce) => voci.any((item) => item.percorso == voce))
        .toList(growable: false);
    final indice = disponibili.indexWhere((voce) => percorso.startsWith(voce));
    if (indice < 0) return;

    final prossimo = indice + (avanti ? 1 : -1);
    if (prossimo < 0 || prossimo >= disponibili.length) return;
    context.go(disponibili[prossimo]);
  }
}

class _NavigazioneMobile extends StatelessWidget {
  const _NavigazioneMobile({required this.voci, required this.percorso});

  final List<VoceMenu> voci;
  final String percorso;

  @override
  Widget build(BuildContext context) {
    const percorsi = <String>[
      '/news',
      '/notifiche',
      '/mentee',
      '/mentore',
      '/eventi',
      '/house-of-mentore',
      '/contatti',
      '/risorse-mentoring',
      '/profilo',
      '/insegnamento',
    ];

    final rapide = <_NavigazioneArea>[
      for (final percorsoVoce in percorsi)
        for (final voce in voci)
          if (voce.percorso == percorsoVoce)
            _NavigazioneArea(
              titolo: voce.titolo,
              icona: voce.icona,
              percorsi: <String>[voce.percorso],
            ),
    ];

    if (rapide.length < 2) return const SizedBox.shrink();

    final indice = rapide.indexWhere((area) => area.contiene(percorso));

    return Material(
      color: Theme.of(context).colorScheme.surface,
      elevation: 3,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 78,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                for (int index = 0; index < rapide.length; index++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: _VoceNavigazioneMobile(
                      area: rapide[index],
                      selezionata: index == indice,
                      onTap: () => context.go(rapide[index].percorsi.first),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Color _coloreNavigazione(BuildContext context, String percorso) {
  final colori = Theme.of(context).colorScheme;
  return switch (percorso) {
    '/news' => colori.primary,
    '/notifiche' => Colors.deepOrange,
    '/mentee' => Colors.teal,
    '/mentore' => Colors.indigo,
    '/insegnamento' => Colors.amber.shade800,
    '/risorse-mentoring' => Colors.purple,
    '/eventi' => Colors.green.shade700,
    '/house-of-mentore' => Colors.cyan.shade700,
    '/contatti' => Colors.pink.shade700,
    '/profilo' => Colors.blueGrey,
    _ when percorso.startsWith('/gestione') => Colors.brown,
    _ => colori.primary,
  };
}

class _NavigazioneArea {
  const _NavigazioneArea({
    required this.titolo,
    required this.icona,
    required this.percorsi,
  });

  final String titolo;
  final IconData icona;
  final List<String> percorsi;

  bool contiene(String percorso) =>
      percorsi.any((voce) => percorso.startsWith(voce));
}

List<String> _gruppoPerPercorso(String percorso) {
  const gruppi = <List<String>>[
    <String>['/news'],
    <String>['/notifiche'],
    <String>['/mentee', '/mentore'],
    <String>['/eventi', '/house-of-mentore'],
    <String>['/profilo', '/insegnamento', '/risorse-mentoring', '/contatti'],
  ];

  for (final gruppo in gruppi) {
    if (gruppo.any((voce) => percorso.startsWith(voce))) return gruppo;
  }
  return const <String>[];
}

class _VoceNavigazioneMobile extends StatelessWidget {
  const _VoceNavigazioneMobile({
    required this.area,
    required this.selezionata,
    required this.onTap,
  });

  final _NavigazioneArea area;
  final bool selezionata;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colori = Theme.of(context).colorScheme;
    final accent = _coloreNavigazione(context, area.percorsi.first);

    return Semantics(
      button: true,
      selected: selezionata,
      label: area.titolo,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          constraints: const BoxConstraints(minWidth: 88),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selezionata
                ? accent.withValues(alpha: 0.14)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(area.icona, size: 23, color: accent),
              const SizedBox(height: 3),
              Text(
                area.titolo,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  fontWeight: selezionata ? FontWeight.w700 : FontWeight.w500,
                  color: selezionata ? accent : colori.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PannelloMenu extends StatelessWidget {
  const _PannelloMenu({
    required this.voci,
    required this.percorso,
    required this.sessione,
    required this.novitaController,
    required this.chiudiPrimaDiNavigare,
  });

  final List<VoceMenu> voci;
  final String percorso;
  final SessioneController sessione;
  final MenuNovitaController novitaController;
  final bool chiudiPrimaDiNavigare;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 48,
                  height: 48,
                  child: Image.asset(
                    AppBranding.logoAssetWOtext,
                    fit: BoxFit.contain,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Progetto Mentore\nper la Didattica',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: chiudiPrimaDiNavigare
                  ? _creaVociContestuali(context)
                  : _creaVociDesktop(context),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(12),
            child: OutlinedButton.icon(
              onPressed: sessione.caricamento
                  ? null
                  : () async {
                      if (chiudiPrimaDiNavigare) {
                        Navigator.of(context).pop();
                      }
                      await sessione.esci();
                    },
              icon: const Icon(Icons.logout),
              label: const Text('Esci'),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _creaVociDesktop(BuildContext context) {
    final elementi = <Widget>[];
    MenuSezione? sezionePrecedente;

    for (final voce in voci) {
      if (voce.sezione != sezionePrecedente) {
        sezionePrecedente = voce.sezione;
        if (voce.sezione.titolo.isNotEmpty) {
          elementi.add(
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
              child: Text(
                voce.sezione.titolo,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
          );
        }
      }

      elementi.add(
        ListTile(
          leading: Icon(
            voce.icona,
            color: _coloreNavigazione(context, voce.percorso),
          ),
          title: Text(voce.titolo),
          trailing: _trailingVoce(context, voce),
          selected: percorso.startsWith(voce.percorso),
          onTap: () => context.go(voce.percorso),
        ),
      );
    }

    return elementi;
  }

  List<Widget> _creaVociContestuali(BuildContext context) {
    final elementi = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
        child: Text(
          'AREE PRINCIPALI',
          style: Theme.of(context).textTheme.labelMedium,
        ),
      ),
    ];

    const aree = <_NavigazioneArea>[
      _NavigazioneArea(
        titolo: 'News',
        icona: Icons.newspaper_outlined,
        percorsi: <String>['/news'],
      ),
      _NavigazioneArea(
        titolo: 'Notifiche',
        icona: Icons.notifications_none_outlined,
        percorsi: <String>['/notifiche'],
      ),
      _NavigazioneArea(
        titolo: 'Mentoraggio',
        icona: Icons.groups_outlined,
        percorsi: <String>['/mentee', '/mentore'],
      ),
      _NavigazioneArea(
        titolo: 'Comunità',
        icona: Icons.explore_outlined,
        percorsi: <String>['/eventi', '/house-of-mentore'],
      ),
      _NavigazioneArea(
        titolo: 'Impostazioni',
        icona: Icons.settings_outlined,
        percorsi: <String>[
          '/profilo',
          '/insegnamento',
          '/risorse-mentoring',
          '/contatti',
        ],
      ),
    ];

    for (final area in aree) {
      final primaVoce = voci.cast<VoceMenu?>().firstWhere(
        (voce) => voce != null && area.percorsi.contains(voce.percorso),
        orElse: () => null,
      );
      if (primaVoce == null) continue;

      final attiva = area.contiene(percorso);
      elementi.add(
        ListTile(
          leading: Icon(
            area.icona,
            color: _coloreNavigazione(context, area.percorsi.first),
          ),
          title: Text(
            area.titolo,
            style: TextStyle(fontWeight: attiva ? FontWeight.w700 : null),
          ),
          selected: attiva,
          onTap: () => context.go(primaVoce.percorso),
        ),
      );
    }

    final gruppoAttivo = _gruppoPerPercorso(percorso);
    if (gruppoAttivo.length > 1) {
      elementi.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 18, 16, 6),
          child: Text(
            'IN QUESTA AREA',
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
      );
      for (final percorsoGruppo in gruppoAttivo) {
        final voce = voci.where((item) => item.percorso == percorsoGruppo);
        if (voce.isEmpty) continue;
        final item = voce.first;
        elementi.add(
          ListTile(
            contentPadding: const EdgeInsets.only(left: 32, right: 16),
            leading: Icon(
              item.icona,
              size: 20,
              color: _coloreNavigazione(context, item.percorso),
            ),
            title: Text(item.titolo),
            selected: percorso.startsWith(item.percorso),
            onTap: () => context.go(item.percorso),
          ),
        );
      }
    }

    final gestione = voci
        .where((voce) => voce.sezione == MenuSezione.gestione)
        .toList(growable: false);
    if (gestione.isNotEmpty) {
      elementi.add(const Divider(height: 24));
      elementi.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: Text(
            'GESTIONE',
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
      );
      elementi.addAll(
        gestione.map(
          (voce) => ListTile(
            leading: Icon(
              voce.icona,
              color: _coloreNavigazione(context, voce.percorso),
            ),
            title: Text(voce.titolo),
            selected: percorso.startsWith(voce.percorso),
            trailing: _trailingVoce(context, voce),
            onTap: () {
              if (chiudiPrimaDiNavigare) {
                Navigator.of(context).pop();
              }
              context.go(voce.percorso);
            },
          ),
        ),
      );
    }

    return elementi;
  }

  Widget? _trailingVoce(BuildContext context, VoceMenu voce) {
    if (voce.percorso == '/notifiche') {
      return const _NotificheBadge();
    }

    if (!novitaController.nuova(voce.percorso)) {
      return null;
    }

    return const _NuovoPallino();
  }
}

// ============================================================================
// BADGE NOTIFICHE NON LETTE
// ============================================================================

class _NotificheBadge extends StatelessWidget {
  const _NotificheBadge();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: NotifichePushService.instance.nonLette,
      builder: (context, nonLette, _) {
        if (nonLette <= 0) {
          return const SizedBox.shrink();
        }

        return Badge(label: Text(nonLette > 99 ? '99+' : '$nonLette'));
      },
    );
  }
}

// ============================================================================
// INDICATORE NUOVO CONTENUTO
// ============================================================================

class _NuovoPallino extends StatelessWidget {
  const _NuovoPallino();

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Nuovo contenuto',
      child: Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}
