import '/auth/firebase_auth/auth_util.dart';
import '/components/out_of_plays_popup_dialog.dart';
import '/utils/referral_game_home_slot.dart';
import '/backend/backend.dart';
import '/utils/play_balance.dart';
import '/backend/schema/enums/enums.dart';
import '/components/app_bar_joueur_widget.dart';
import '/components/bonus_game_card_widget.dart';
import '/components/monthly_challenge_banner_widget.dart'
    show showMonthlyChallengeDetails;
import '/components/custom_nav_bar_joueur_widget.dart';
import '/components/game_card_widget.dart';
import '/components/list_empty_component_widget.dart';
import '/components/share_promo_banner_widget.dart';
import '/components/referral_bonus_congrats_dialog.dart';
import '/components/referral_ticket_congrats_dialog.dart';
import '/components/bonus_reserve_announcement_dialog.dart';
import '/utils/bonus_reserve_announcement.dart';
import '/utils/referral_bonus_notice.dart';
import '/flutter_flow/app_styles.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/models/share_promo_models.dart';
import '/models/monthly_challenge_models.dart';
import '/services/share_promo_service.dart';
import '/services/monthly_challenge_service.dart';
import '/services/global_ticker_service.dart';
import '/services/ad_system_service.dart';
import '/utils/ad_system_utils.dart';
import '/widgets/recent_winners_ticker.dart';
import '/widgets/proxiplay_loading_logo.dart';
import '/widgets/proxiplay_network_image.dart';
import '/widgets/referral_game_card.dart';
import '/flutter_flow/custom_functions.dart' as functions;
import '/index.dart';
import '/utils/perf_trace.dart';
import '/utils/proxiplay_layout.dart';
import '/utils/share_links.dart';
import '/utils/winner_identity.dart';
import 'home_games_logic.dart';
import 'share_promo_banner_logic.dart';
import 'merchant_referral_banner_logic.dart';
import '/utils/referral_share_copy.dart';
import '/widgets/ad_banner_zone.dart';
import '/widgets/open_ad_gate.dart';
import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:text_search/text_search.dart';
import 'home_joueur_page_model.dart';
export 'home_joueur_page_model.dart';

/// mettre un jeu en favori
class HomeJoueurPageWidget extends StatefulWidget {
  const HomeJoueurPageWidget({super.key});

  static String routeName = 'HomeJoueurPage';
  static String routePath = 'homeJoueurPage';

  @override
  State<HomeJoueurPageWidget> createState() => _HomeJoueurPageWidgetState();
}

class _HomeJoueurPageWidgetState extends State<HomeJoueurPageWidget>
    with WidgetsBindingObserver {
  static final Map<String, String> _cityFormatCache = {};
  static const double _homeSectionTitleLeftInset = 4.0;
  static const double _homeHorizontalCardGap = 10.0;
  static const double _homePageHorizontalPadding = 20.0;

  /// Rythme vertical de la Home (section "adult_standard" — celle qui
  /// affiche Bonus fidelite) : chaque titre de section colle a son propre
  /// contenu (petit espace apres lui) et se detache nettement de ce qui
  /// le precede (grand espace avant lui) — jamais l'inverse. Le ticker
  /// "Ils ont gagne" n'a pas de titre propre : il joue le role de
  /// "contenu" de la section qui le precede (petit espace avant lui), et
  /// c'est le titre suivant qui porte le grand espace de separation.
  static const double _homeSpaceBeforeTitle = 5.0;
  static const double _homeSpaceAfterTitle = 2.0;

  /// Espace apres la carte "Bonus fidelite", pour egaler visuellement le
  /// "matelas" dont beneficient gratuitement les carrousels de jeux
  /// (Nouveautes, Jeux a la une...) : leur conteneur a une hauteur fixe
  /// (AppStyles.gameCardHeight + 8.0) plus grande que le contenu reel des
  /// cartes, ce qui laisse un espace visible avant le titre suivant. La
  /// carte Bonus, elle, se dimensionne exactement sur son contenu — sans
  /// ce SizedBox explicite, elle collerait a la section suivante.
  static const double _bonusZoneTrailingSpace = 20.0;

  late HomeJoueurPageModel _model;
  final _sharePromoService = SharePromoService();

  final scaffoldKey = GlobalKey<ScaffoldState>();
  // Repere la section "Bonus fidelite" dans le corps scrollable pour que
  // le badge de rappel du header puisse y faire defiler (voir
  // _scrollToBonusFideliteSection). Attache a un KeyedSubtree stable,
  // present que la section soit affichee ou masquee (SizedBox.shrink()).
  final _bonusFideliteSectionKey = GlobalKey();
  bool _homeDataReady = false;
  bool _isRefreshingOnResume = false;
  DateTime? _lastResumeRefresh;
  late Future<SharePromoStateViewModel?> _sharePromoFuture;
  SharePromoStateViewModel? _latestSharePromoState;
  final _inviteBannerRefresh = HomeInviteBannerRefresh();
  int _sharePromoRequest = 0;
  String? _sharePromoRequestUid;
  // Bloc "Parrainer un commercant" (bas de Home), pilotable sans release
  // depuis app_config/merchant_referral.enabled -- meme logique fail-closed
  // que le bonus de parrainage joueur ci-dessus (voir
  // merchant_referral_banner_logic.dart).
  late Future<bool?> _merchantReferralEnabledFuture;
  // Bandeau publicitaire Home (apres "JEUX A LA UNE"), meme doctrine
  // fail-closed, config dans ads/home_banner (systeme publicitaire vendu
  // en direct, pas AdMob -- voir ad_system_utils.dart).
  late Future<AdPlacementConfig?> _adHomeBannerFuture;
  // Second bandeau Home, juste sous le bloc de parrainage commerçant.
  late Future<AdPlacementConfig?> _adHomeReferralBannerFuture;
  final _adSystemService = AdSystemService();
  late Future<List<MonthlyChallengeStateViewModel>> _monthlyChallengeFuture;
  List<MonthlyChallengeStateViewModel> _latestMonthlyChallengeStates = const [];
  final _monthlyChallengeService = MonthlyChallengeService();
  final Map<String, Future<EnseignesRecord>> _enseigneFutureCache = {};
  final Map<String, Future<Map<String, EnseignesRecord>>>
      _featuredEnseignesSectionCache = {};
  final Map<String, Future<Map<String, EnseignesRecord>>>
      _endingSoonEnseignesSectionCache = {};
  final Map<String, Future<Map<String, EnseignesRecord>>>
      _newGamesEnseignesSectionCache = {};
  late final DateTime _homeGamesQueryStart;
  late Stream<List<GamesRecord>> _recentlyEndedGamesStream;
  late final Stream<QuerySnapshot<Map<String, dynamic>>>
      _activeAnimationsStream;
  // Same query as _activeAnimationsStream, for "Jeux terminés" only.
  late final Stream<QuerySnapshot<Map<String, dynamic>>>
      _finishedAnimationsStream;
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _qrOnlyGamesStream;
  late final Stream<QuerySnapshot<Map<String, dynamic>>>
      _activeReferralGamesStream;
  // Une seule écoute de _activeReferralGamesStream (1.1.5, point 13) : elle
  // alimente les deux emplacements de la rubrique « Le jeu du parrainage ».
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
      _activeReferralGamesSubscription;
  QueryDocumentSnapshot<Map<String, dynamic>>? _activeReferralGame;
  bool _activeReferralGamesLoaded = false;
  Future<({QueryDocumentSnapshot<Map<String, dynamic>> game, String winnerLabel})?>?
      _lastDrawnReferralGameFuture;
  final Map<String, Stream<DocumentSnapshot<Map<String, dynamic>>>>
      _publicAnimationWinnerStreams = {};

  Future<void> _ensureTickerLoaded() async {
    if (FFAppState().globalTickerMessages.isNotEmpty) {
      return;
    }

    final tickerSnapshot = await const GlobalTickerService().fetchOnce();
    if (!mounted || tickerSnapshot == null || tickerSnapshot.messages.isEmpty) {
      return;
    }

    FFAppState().update(() {
      FFAppState().setGlobalTickerData(
        totalPlayers: tickerSnapshot.totalPlayers,
        totalGamesPlayed: tickerSnapshot.totalGamesPlayed,
        totalMerchants: tickerSnapshot.totalMerchants,
        messages: tickerSnapshot.messages,
        updatedAt: tickerSnapshot.updatedAt,
      );
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _model = createModel(context, () => HomeJoueurPageModel());
    PerfTrace.log('HOME_INIT');
    PerfTrace.log('HOME_DATA_LOADING_START');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      PerfTrace.log('HOME_FIRST_FRAME');
      if (mounted) {
        _markHomeDataReady();
      }
    });

    logFirebaseEvent('screen_view',
        parameters: {'screen_name': 'HomeJoueurPage'});

    _model.textController ??= TextEditingController();
    _model.textFieldFocusNode ??= FocusNode();
    // The timestamp is deliberately stable for this Home instance. A fresh
    // `DateTime.now()` in build made Firestore consider the ending-soon query
    // different on every reconstruction, recreating its paged listener.
    // Visibility is still evaluated with the current time below.
    _homeGamesQueryStart = getCurrentTimestamp;
    _recentlyEndedGamesStream = _createRecentlyEndedGamesStream();
    _activeAnimationsStream = FirebaseFirestore.instance
        .collection('animations')
        .where('status', isEqualTo: 'active')
        .snapshots();
    // Each stored stream feeds exactly one StreamBuilder: a Firestore
    // snapshots() stream is a broadcast stream that does not replay its last
    // snapshot, so a second StreamBuilder subscribing later would wait
    // forever ("Jeux terminés" stuck on "Chargement..." on device).
    _finishedAnimationsStream = FirebaseFirestore.instance
        .collection('animations')
        .where('status', isEqualTo: 'active')
        .snapshots();
    _qrOnlyGamesStream = FirebaseFirestore.instance
        .collection('games')
        .where('access_mode', isEqualTo: 'qr_only')
        .snapshots();
    _activeReferralGamesStream = FirebaseFirestore.instance
        .collection('referral_games')
        .where('status', isEqualTo: 'active')
        .limit(1)
        .snapshots();
    _sharePromoFuture = _loadSharePromoState();
    _merchantReferralEnabledFuture = _loadMerchantReferralEnabled();
    _adHomeBannerFuture = _loadAdHomeBannerConfig();
    _adHomeReferralBannerFuture = _loadAdHomeReferralBannerConfig();
    _monthlyChallengeFuture = _loadMonthlyChallengeState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ensureTickerLoaded();
    });
    // Annonce unique de la reserve de parties bonus (1.1.4).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_presentBonusReserveAnnouncement());
    });
  }

  Stream<List<GamesRecord>> _createRecentlyEndedGamesStream() {
    // The limit and the client-side 30-day rule are intentionally unchanged:
    // historical documents do not all have fields compatible with a stricter
    // Firestore query. Keeping the stream instance stable prevents a new
    // listener on every Home reconstruction.
    return queryGamesRecord(
      queryBuilder: (query) => query.orderBy('end_date', descending: true),
      limit: 80,
    );
  }

  Stream<DocumentSnapshot<Map<String, dynamic>>> _publicWinnerStream(
    String animationId,
  ) =>
      _publicAnimationWinnerStreams.putIfAbsent(
        animationId,
        () => FirebaseFirestore.instance
            .doc('animations/$animationId/public_winner/current')
            .snapshots(),
      );

  void _markHomeDataReady({int? itemCount}) {
    if (_homeDataReady) {
      return;
    }
    _homeDataReady = true;
    PerfTrace.log('HOME_DATA_LOADING_END', itemCount: itemCount);
    if (mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {});
        }
      });
    }
  }

  bool _isGameVisibleForPlayer(GamesRecord game) {
    // Les jeux qr_only ne se jouent pas librement depuis l'app : ils ont
    // leur propre rubrique dediee ("SCANS EN BOUTIQUE", voir
    // _buildActiveAnimationsSection) et ne doivent pas apparaitre dans les
    // carrousels generalistes (Nouveautes, Bientot finis, A la une...) qui
    // utilisent tous ce filtre de visibilite commun.
    if (game.accessMode == AccessMode.qr_only) {
      return false;
    }
    if (isGameHiddenFromPlayer(game.snapshotData)) {
      return false;
    }
    return isPlayerHomeGameVisible(
      now: getCurrentTimestamp,
      animationId: game.animationId,
      startDate: game.startDate,
      endDate: game.endDate,
    );
  }

  bool get _showsFullGameCatalog => true;

  void _logHomeGamesSection(
    String sectionName,
    List<GamesRecord> rawGames,
    List<GamesRecord> visibleGames,
  ) {
    debugPrint(
      '[DIAG] section=$sectionName rawIds=${rawGames.map((g) => g.reference.id).toList()} visibleIds=${visibleGames.map((g) => g.reference.id).toList()}',
    );
  }

  void _logHomeSectionSummary({
    required String sectionName,
    required int rawCount,
    required int filteredCount,
    required int sortedCount,
    required int widgetInputCount,
    required int renderItemCount,
  }) {
    debugPrint(
      '[DIAG] summary section=$sectionName raw=$rawCount filtered=$filteredCount sorted=$sortedCount widgetInput=$widgetInputCount renderItem=$renderItemCount',
    );
  }

  void _logHomeRenderItem({
    required String sectionName,
    required int index,
    required GamesRecord game,
  }) {
    debugPrint(
      '[DIAG] render section=$sectionName index=$index id=${game.reference.id} name=${game.name}',
    );
  }

  void _logHomeUserContext({
    required String branchName,
    required bool isMinor,
  }) {
    debugPrint('[DIAG] userContext branch=$branchName isMinor=$isMinor');
  }

  void _logHomeQueryBranch({
    required String sectionName,
    required String branchName,
    required List<String> clauses,
  }) {
    debugPrint(
      '[DIAG] query section=$sectionName branch=$branchName clauses=$clauses',
    );
  }

  Future<void> _runHomeBranchDiagnostics({
    required String branchName,
  }) async {}

  bool _hasVisibleMainPrizeForPlayer(GamesRecord game) {
    return game.hasMainPrize == true && game.prizeValue > 0;
  }

  Future<EnseignesRecord> _getCachedEnseigneFuture(
      DocumentReference enseigneRef) {
    return _enseigneFutureCache.putIfAbsent(
      enseigneRef.path,
      () => EnseignesRecord.getDocumentOnce(enseigneRef),
    );
  }

  Future<EnseignesRecord?> _loadEnseigneForGame(GamesRecord game) async {
    final enseigneRef = game.enseigneId;
    if (enseigneRef == null) {
      return null;
    }
    try {
      return await _getCachedEnseigneFuture(enseigneRef);
    } catch (_) {
      return null;
    }
  }

  String _getGameCardStoreName(GamesRecord game, EnseignesRecord? enseigne) {
    final enseigneName = (enseigne?.name ?? '').trim();
    if (enseigneName.isNotEmpty) {
      return enseigneName;
    }
    return game.enseigneName.trim();
  }

  // Display only city on home game cards.
  String _formatCityOnly(String? value) {
    final raw = (value ?? '').trim();
    if (raw.isEmpty) return '';
    return _cityFormatCache.putIfAbsent(raw, () {
      final withoutZip = raw.replaceFirst(RegExp(r'^\d{5}\s*'), '').trim();
      final cityOnly = withoutZip.isEmpty ? raw : withoutZip;
      return cityOnly
          .split(RegExp(r'\s+'))
          .where((word) => word.isNotEmpty)
          .map(
            (word) => word
                .split('-')
                .where((part) => part.isNotEmpty)
                .map(
                  (part) =>
                      part[0].toUpperCase() + part.substring(1).toLowerCase(),
                )
                .join('-'),
          )
          .join(' ');
    });
  }

  String _getGameCardLocation(EnseignesRecord? enseigne) {
    final city = (enseigne?.city ?? '').trim();
    final address = (enseigne?.address ?? '').trim();
    if (city.isNotEmpty) {
      return _formatCityOnly(city);
    }
    return _formatCityOnly(address);
  }

  Future<Map<String, EnseignesRecord>> _getFeaturedEnseignesForGames(
    List<GamesRecord> games,
  ) {
    final enseignePaths = games
        .map((game) => game.enseigneId?.path)
        .whereType<String>()
        .toSet()
        .toList()
      ..sort();
    final cacheKey = enseignePaths.join('|');

    return _featuredEnseignesSectionCache.putIfAbsent(cacheKey, () async {
      final futures = games
          .map((game) => game.enseigneId)
          .whereType<DocumentReference>()
          .toSet()
          .map((enseigneRef) async {
        final enseigne = await _getCachedEnseigneFuture(enseigneRef);
        return MapEntry(enseigneRef.path, enseigne);
      });

      final entries = await Future.wait(futures);
      return {
        for (final entry in entries) entry.key: entry.value,
      };
    });
  }

  Future<Map<String, EnseignesRecord>> _getEndingSoonEnseignesForGames(
    List<GamesRecord> games,
  ) {
    final enseignePaths = games
        .map((game) => game.enseigneId?.path)
        .whereType<String>()
        .toSet()
        .toList()
      ..sort();
    final cacheKey = enseignePaths.join('|');

    return _endingSoonEnseignesSectionCache.putIfAbsent(cacheKey, () async {
      final futures = games
          .map((game) => game.enseigneId)
          .whereType<DocumentReference>()
          .toSet()
          .map((enseigneRef) async {
        final enseigne = await _getCachedEnseigneFuture(enseigneRef);
        return MapEntry(enseigneRef.path, enseigne);
      });

      final entries = await Future.wait(futures);
      return {
        for (final entry in entries) entry.key: entry.value,
      };
    });
  }

  Future<Map<String, EnseignesRecord>> _getNewGamesEnseignesForGames(
    List<GamesRecord> games,
  ) {
    final enseignePaths = games
        .map((game) => game.enseigneId?.path)
        .whereType<String>()
        .toSet()
        .toList()
      ..sort();
    final cacheKey = enseignePaths.join('|');

    return _newGamesEnseignesSectionCache.putIfAbsent(cacheKey, () async {
      final futures = games
          .map((game) => game.enseigneId)
          .whereType<DocumentReference>()
          .toSet()
          .map((enseigneRef) async {
        final enseigne = await _getCachedEnseigneFuture(enseigneRef);
        return MapEntry(enseigneRef.path, enseigne);
      });

      final entries = await Future.wait(futures);
      return {
        for (final entry in entries) entry.key: entry.value,
      };
    });
  }

  Future<void> _openGameDetails(GamesRecord game) async {
    final enseigne = await _loadEnseigneForGame(game);
    if (!mounted) {
      return;
    }
    final enseigneParam = enseigne != null
        ? serializeParam(
            enseigne,
            ParamType.Document,
          )
        : serializeParam(
            game.enseigneId,
            ParamType.DocumentReference,
          );
    await context.pushNamed(
      JeuDetailJoueurPageWidget.routeName,
      queryParameters: {
        'gameDoc': serializeParam(
          game,
          ParamType.Document,
        ),
        'enseigneDoc': enseigneParam,
      }.withoutNulls,
      extra: <String, dynamic>{
        'gameDoc': game,
        if (enseigne != null) 'enseigneDoc': enseigne,
        'source': 'home',
        kTransitionInfoKey: const TransitionInfo(
          hasTransition: true,
          transitionType: PageTransitionType.rightToLeft,
        ),
      },
    );
    await refreshCurrentUserDocument();
    if (mounted) {
      safeSetState(() {});
    }
  }

  double _computeHomeCardWidth(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final availableWidth = screenWidth - (_homePageHorizontalPadding * 2);
    final twoColumnWidth = (availableWidth - _homeHorizontalCardGap) / 2;
    return twoColumnWidth.clamp(140.0, AppStyles.gameCardWidth);
  }

  // "Jeux à la une" lists commercial games only: the referral game has its own
  // section, _buildReferralGamesZone, so it is never shown twice.
  Widget _buildFeaturedGamesCarousel(
    BuildContext context,
    List<GamesRecord> featuredGames,
    String sectionName,
  ) {
    if (featuredGames.isEmpty) {
      return const SizedBox(
        height: AppStyles.gameCardHeight,
        child: ListEmptyComponentWidget(
          title: 'Liste vide',
          description: 'Il n\'y a pas de jeux pour le moment',
        ),
      );
    }

    return FutureBuilder<Map<String, EnseignesRecord>>(
      future: _getFeaturedEnseignesForGames(featuredGames),
      builder: (context, enseignesSnapshot) {
        final enseignesByPath =
            enseignesSnapshot.data ?? const <String, EnseignesRecord>{};
        _logHomeSectionSummary(
          sectionName: sectionName,
          rawCount: featuredGames.length,
          filteredCount: featuredGames.length,
          sortedCount: featuredGames.length,
          widgetInputCount: featuredGames.length,
          renderItemCount: featuredGames.length,
        );

        return ListView.separated(
          padding: EdgeInsets.zero,
          primary: false,
          scrollDirection: Axis.horizontal,
          itemCount: featuredGames.length,
          separatorBuilder: (_, __) =>
              const SizedBox(width: _homeHorizontalCardGap),
          itemBuilder: (context, index) {
            final game = featuredGames[index];
            _logHomeRenderItem(
              sectionName: sectionName,
              index: index,
              game: game,
            );
            final enseigne = game.enseigneId != null
                ? enseignesByPath[game.enseigneId!.path]
                : null;

            return _buildHomeGameCard(
              game: game,
              enseigne: enseigne,
              prizeText: game.prizeValue == 0
                  ? 'Gains instantan\u00E9s'
                  : _formatEuroAmount(game.prizeValue),
              endDateText: game.endDate != null
                  ? "Jusqu'au : ${dateTimeFormat('d/M/y', game.endDate, locale: FFLocalizations.of(context).languageCode)}"
                  : "Jusqu'au : -",
              onTap: () async {
                await _openGameDetails(game);
              },
            );
          },
        );
      },
    );
  }

  /// Le dernier jeu de parrainage tiré, avec son gagnant, pendant 14 jours
  /// après le tirage (1.1.5, point 13). Seul le dernier tiré compte : s'il est masqué
  /// depuis l'Admin (`ended_hidden`), rien n'est affiché, et un ancien jeu
  /// tiré ne réapparaît jamais. Filtre d'égalité seul (pas d'index composé) ;
  /// les jeux de parrainage sont peu nombreux.
  Future<({QueryDocumentSnapshot<Map<String, dynamic>> game, String winnerLabel})?>
      _loadLastDrawnReferralGame() async {
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('referral_games')
          .where('status', whereIn: kTerminatedReferralGameStatuses)
          .get();
      final last = pickLastDrawnReferralGame(snapshot.docs,
          now: DateTime.now());
      if (last == null) {
        return null;
      }
      return (
        game: last,
        winnerLabel: await fetchReferralGameWinnerLabel(last.id),
      );
    } catch (error) {
      debugPrint('[home] last drawn referral game failed: $error');
      return null;
    }
  }

  /// Ouvre l'unique écoute des jeux de parrainage actifs, après la garde
  /// invité des deux emplacements. Un jeu qui n'est plus actif (tiré,
  /// suspendu) fait relire le dernier jeu tiré.
  void _listenActiveReferralGames() {
    if (_activeReferralGamesSubscription != null) {
      return;
    }
    _activeReferralGamesSubscription =
        _activeReferralGamesStream.listen((snapshot) {
      final active = snapshot.docs.isEmpty ? null : snapshot.docs.first;
      if (_inviteBannerRefresh.onActiveGameChanged(active?.id)) {
        _reloadSharePromoStateAfterBuild();
      }
      final previousId = _activeReferralGame?.id;
      safeSetState(() {
        if (previousId != null && previousId != active?.id) {
          _lastDrawnReferralGameFuture = null;
        }
        _activeReferralGame = active;
        _activeReferralGamesLoaded = true;
      });
    }, onError: (Object error) {
      debugPrint('[home] active referral games failed: $error');
    });
  }

  /// En-tête, phrase et carte de la rubrique « LE JEU DU PARRAINAGE ».
  Widget _referralGameSection(
    BuildContext context,
    QueryDocumentSnapshot<Map<String, dynamic>> game,
    String intro, {
    required Key key,
    String? winnerLabel,
  }) =>
      Column(
        key: key,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _sectionHeader(
          context,
          'LE JEU DU PARRAINAGE',
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                intro,
                style: FlutterFlowTheme.of(context).bodyMedium.override(
                      font: GoogleFonts.inter(
                        fontWeight: FontWeight.w500,
                        fontStyle:
                            FlutterFlowTheme.of(context).bodyMedium.fontStyle,
                      ),
                      color: FlutterFlowTheme.of(context).secondaryText,
                      letterSpacing: 0.0,
                    ),
              ),
              const SizedBox(height: 10.0),
              // Wide banner, like the "JEUX A SCANNER" cards.
              ReferralGameCard(
                gameSnapshot: game,
                wide: true,
                winnerLabel: winnerLabel,
              ),
              // Same space after the card as the "BONUS FIDÉLITÉ" one, so
              // the next title does not touch it.
              const SizedBox(height: _bonusZoneTrailingSpace),
            ],
          ),
        ),
      );

  /// "LE JEU DU PARRAINAGE", emplacement prioritaire : le jeu actif seulement.
  /// Hidden (no space taken) without an active game or for a guest: a guest
  /// never queries referral_games (rules require auth).
  Widget _buildReferralGamesZone(BuildContext context) {
    if (isGuestOrAnonymous || currentUserUid.isEmpty) {
      return const SizedBox.shrink();
    }
    _listenActiveReferralGames();
    final active = _activeReferralGame;
    if (active == null) {
      return const SizedBox.shrink();
    }
    // No promise of a win: tickets give a chance in the draw.
    return _referralGameSection(
      context,
      active,
      'Parrainez vos amis, obtenez des tickets et tentez votre chance\u00A0!',
      key: const ValueKey('referral-games-zone'),
    );
  }

  /// "LE JEU DU PARRAINAGE" une fois le tirage effectué (1.1.5, point 13) :
  /// après « Jeux terminés », avant le parrainage commerçant et la publicité.
  /// Jamais en même temps qu'un jeu actif ; rien pour un invité ni pour un
  /// dernier jeu masqué.
  Widget _buildDrawnReferralGameZone(BuildContext context) {
    if (isGuestOrAnonymous || currentUserUid.isEmpty) {
      return const SizedBox.shrink();
    }
    _listenActiveReferralGames();
    if (!_activeReferralGamesLoaded || _activeReferralGame != null) {
      return const SizedBox.shrink();
    }
    _lastDrawnReferralGameFuture ??= _loadLastDrawnReferralGame();
    return FutureBuilder(
      future: _lastDrawnReferralGameFuture,
      builder: (context, drawnSnapshot) {
        final drawn = drawnSnapshot.data;
        if (drawn == null) {
          return const SizedBox.shrink();
        }
        return _referralGameSection(
          context,
          drawn.game,
          'Le tirage a eu lieu, merci à tous les parrains\u00A0!',
          key: const ValueKey('drawn-referral-game-zone'),
          winnerLabel: drawn.winnerLabel,
        );
      },
    );
  }

  Widget _buildHomeGamesCarousel(
    BuildContext context,
    List<GamesRecord> games, {
    required String sectionName,
    required String emptyTitle,
    required String emptyDescription,
  }) {
    if (games.isEmpty) {
      return SizedBox(
        height: AppStyles.gameCardHeight,
        child: ListEmptyComponentWidget(
          title: emptyTitle,
          description: emptyDescription,
        ),
      );
    }

    _logHomeSectionSummary(
      sectionName: sectionName,
      rawCount: games.length,
      filteredCount: games.length,
      sortedCount: games.length,
      widgetInputCount: games.length,
      renderItemCount: games.length,
    );

    return ListView.separated(
      padding: EdgeInsets.zero,
      primary: false,
      scrollDirection: Axis.horizontal,
      itemCount: games.length,
      separatorBuilder: (_, __) =>
          const SizedBox(width: _homeHorizontalCardGap),
      itemBuilder: (context, index) {
        final game = games[index];
        _logHomeRenderItem(
          sectionName: sectionName,
          index: index,
          game: game,
        );
        return _buildHomeGameCard(
          game: game,
          prizeText: game.prizeValue == 0
              ? 'Gains instantan\u00E9s'
              : _formatEuroAmount(game.prizeValue),
          endDateText: game.endDate != null
              ? "Jusqu'au : ${dateTimeFormat('d/M/y', game.endDate, locale: FFLocalizations.of(context).languageCode)}"
              : "Jusqu'au : -",
          onTap: () async {
            await _openGameDetails(game);
          },
        );
      },
    );
  }

  String _describeHomeGamesError(Object? error) {
    if (error is FirebaseException) {
      switch (error.code) {
        case 'permission-denied':
          return 'La lecture des jeux a été refusée. Réessayez dans un instant.';
        case 'failed-precondition':
          return 'La configuration des jeux est incomplète. Réessayez bientôt.';
        case 'unavailable':
          return 'Le service est temporairement indisponible. Vérifiez votre connexion.';
        default:
          return 'Impossible de charger les jeux pour le moment.';
      }
    }
    return 'Impossible de charger les jeux pour le moment.';
  }

  Widget _buildHomeCarouselLoading({
    String message = 'Chargement des jeux...',
  }) {
    return SizedBox(
      height: AppStyles.gameCardHeight,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(
              width: 26.0,
              height: 26.0,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            ),
            const SizedBox(height: 12.0),
            Text(
              message,
              textAlign: TextAlign.center,
              style: FlutterFlowTheme.of(context).bodyMedium,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHomeCarouselError({
    required Object? error,
    required VoidCallback onRetry,
  }) {
    return SizedBox(
      height: AppStyles.gameCardHeight,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                _describeHomeGamesError(error),
                textAlign: TextAlign.center,
                style: FlutterFlowTheme.of(context).bodyMedium,
              ),
              const SizedBox(height: 12.0),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 18.0),
                label: const Text('Réessayer'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHomeGameCard({
    required GamesRecord game,
    EnseignesRecord? enseigne,
    required String prizeText,
    required String endDateText,
    required Future<void> Function() onTap,
    String? winnerText,
    String? badgeText,
    String finishedInfoText = 'Jeu termin\u00E9',
    int winnerMaxLines = 1,
    bool isFinished = false,
    bool fitContent = true,
    double? width,
    double? height,
    double? imageHeight,
  }) {
    Widget buildCard(EnseignesRecord? resolvedEnseigne) {
      return GameCardWidget(
        title: game.name,
        imageUrl: game.photo,
        storeName: _getGameCardStoreName(game, resolvedEnseigne),
        city: _getGameCardLocation(resolvedEnseigne),
        prizeText: prizeText,
        endDateText: endDateText,
        badgeText: badgeText,
        winnerText: winnerText,
        gameAccessType: game.type,
        accessMode: game.accessMode,
        finishedInfoText: finishedInfoText,
        winnerMaxLines: winnerMaxLines,
        isFinished: isFinished,
        fitContent: fitContent,
        width: width ?? _computeHomeCardWidth(context),
        height: height,
        imageHeight: imageHeight,
        enseigneRef: resolvedEnseigne?.reference,
        // Les tickets ne comptent que pour le tirage au sort du lot
        // principal (voir games/{id}/participants) : pas de badge sur un
        // jeu qui n'a pas de lot principal configure.
        gameRef: _hasVisibleMainPrizeForPlayer(game) ? game.reference : null,
        onTap: () async {
          await onTap();
        },
      );
    }

    final location = _getGameCardLocation(enseigne);
    if (location.isNotEmpty || game.enseigneId == null) {
      return buildCard(enseigne);
    }

    return FutureBuilder<EnseignesRecord>(
      future: _getCachedEnseigneFuture(game.enseigneId!),
      builder: (context, snapshot) {
        return buildCard(snapshot.data ?? enseigne);
      },
    );
  }

  Future<SharePromoStateViewModel?> _loadSharePromoState() async {
    final request = ++_sharePromoRequest;
    if (isGuestOrAnonymous || currentUserUid.isEmpty) {
      _sharePromoRequestUid = null;
      _latestSharePromoState = null;
      return null;
    }
    final uid = currentUserUid;
    _sharePromoRequestUid = uid;
    final state = await loadWithRetries(
      _sharePromoService.getSharePromoState,
      isCurrent: () =>
          mounted && request == _sharePromoRequest && currentUserUid == uid,
    );
    // An older answer never replaces the one of a newer request.
    if (request != _sharePromoRequest) {
      return null;
    }
    _latestSharePromoState = state;
    if (state != null) {
      _presentReferralBonusNotice(state.referralBonusNotice);
      _presentReferralTicketNotice(state.referralTicketNotice);
    }
    return state;
  }

  /// Reads the invite banner state again, after the current build.
  void _reloadSharePromoStateAfterBuild() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      safeSetState(() {
        _sharePromoFuture = _loadSharePromoState();
      });
    });
  }

  /// Congratulation of a granted referral bonus: once per bonus, never after
  /// it has expired (checked again when the window is about to show).
  void _presentReferralBonusNotice(ReferralBonusNotice? notice) {
    if (!takeReferralBonusNotice(currentUserUid, notice, DateTime.now())) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !notice!.isActiveAt(DateTime.now())) {
        return;
      }
      // Presented: acknowledged for every device, whatever the outcome.
      unawaited(_sharePromoService
          .acknowledgeReferralBonusNotice(notice.referralId)
          .catchError((_) {}));
      await showDialog<void>(
        context: context,
        builder: (_) => const ReferralBonusCongratsDialog(),
      );
    });
  }

  /// Annonce de la reserve de parties bonus (1.1.4) : une seule fois par
  /// compte sur cet appareil (voir bonus_reserve_announcement.dart). Rien
  /// n'est ecrit sur le serveur ; les regles de jeu ne changent pas.
  Future<void> _presentBonusReserveAnnouncement() async {
    // Laisse l'accueil s'installer (redirections, fenetre de mise a jour).
    await Future<void>.delayed(const Duration(milliseconds: 800));
    if (!mounted) {
      return;
    }
    final isAudience = isBonusReserveAnnouncementAudience(
      accountId: currentUserUid,
      isGuestOrAnonymous: isGuestOrAnonymous,
      userRole: currentUserDocument?.userRole?.name,
    );
    // Une autre fenetre est ouverte : l'annonce attendra une prochaine
    // ouverture de l'accueil, sans etre comptee comme vue.
    if (!isAudience || !(ModalRoute.of(context)?.isCurrent ?? false)) {
      return;
    }
    if (!await takeBonusReserveAnnouncement(currentUserUid) || !mounted) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (_) => const BonusReserveAnnouncementDialog(),
    );
  }

  /// Confirmation of a referral game ticket: once per ticket, apart from the
  /// classic bonus window (the server sends it only before the draw).
  void _presentReferralTicketNotice(ReferralTicketNotice? notice) {
    if (!takeReferralTicketNotice(currentUserUid, notice)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        return;
      }
      unawaited(_sharePromoService
          .acknowledgeReferralTicketNotice(notice!.referralId)
          .catchError((_) {}));
      final openGame = await showDialog<bool>(
        context: context,
        builder: (_) => ReferralTicketCongratsDialog(notice: notice),
      );
      if (openGame == true && mounted) {
        context.pushNamed(
          ReferralGameDetailJoueurPageWidget.routeName,
          queryParameters: {'gameId': notice.gameId},
          extra: <String, dynamic>{'gameId': notice.gameId},
        );
      }
    });
  }

  Future<bool?> _loadMerchantReferralEnabled() async {
    try {
      final snapshot = await FirebaseFirestore.instance
          .doc('app_config/merchant_referral')
          .get();
      return snapshot.data()?['enabled'] as bool?;
    } catch (_) {
      return null;
    }
  }

  Future<AdPlacementConfig?> _loadAdHomeBannerConfig() async {
    try {
      return await _adSystemService.getDisplayablePlacement('home_banner',
          signedIn: !isGuestOrAnonymous && currentUserUid.isNotEmpty);
    } catch (_) {
      return null;
    }
  }

  Future<AdPlacementConfig?> _loadAdHomeReferralBannerConfig() async {
    try {
      return await _adSystemService.getDisplayablePlacement(
        'home_banner_referral',
        signedIn: !isGuestOrAnonymous && currentUserUid.isNotEmpty,
      );
    } catch (_) {
      return null;
    }
  }

  Future<List<MonthlyChallengeStateViewModel>>
      _loadMonthlyChallengeState() async {
    if (isGuestOrAnonymous || currentUserUid.isEmpty) {
      _latestMonthlyChallengeStates = const [];
      return const [];
    }
    try {
      final states = await _monthlyChallengeService.getMonthlyChallengesState();
      _latestMonthlyChallengeStates = states;
      for (final state in states.where((state) => state.showCard)) {
        logFirebaseEvent(
          'monthly_challenge_viewed',
          parameters: {
            'month': state.month,
            'challenge_id': state.challengeId,
            'type': state.type,
            'qualified': state.qualified,
            'active_days': state.activeDaysCount,
            'target_days': state.targetDays,
          },
        );
        logFirebaseEvent(
          'monthly_challenge_progress',
          parameters: {
            'month': state.month,
            'challenge_id': state.challengeId,
            'type': state.type,
            'active_days': state.activeDaysCount,
            'target_days': state.targetDays,
            'remaining_days': state.remainingDays,
          },
        );
        if (state.qualified) {
          logFirebaseEvent(
            'monthly_challenge_qualified',
            parameters: {
              'month': state.month,
              'challenge_id': state.challengeId,
              'type': state.type,
              'active_days': state.activeDaysCount,
            },
          );
        }
      }
      return states;
    } catch (error, stackTrace) {
      debugPrint('monthly_challenge_state_load_failed: $error\n$stackTrace');
      _latestMonthlyChallengeStates = const [];
      return const [];
    }
  }

  SharePromoData? _buildSharePromoData(SharePromoStateViewModel? state) {
    if (state == null || !state.showBanner || state.kind == null) {
      return null;
    }

    switch (state.kind) {
      case 'rewardAvailable':
        return SharePromoData(
          kind: SharePromoKind.rewardAvailable,
          title: _normalizeVisibleText(
            state.title,
            fallback: 'R\u00E9compense disponible',
          ),
          subtitle: _normalizeVisibleText(
            state.message,
            fallback: 'Votre bonus de parrainage est disponible.',
          ),
          ctaLabel: _normalizeVisibleText(
            state.ctaText,
            fallback: 'Mes lots',
          ),
          icon: Icons.card_giftcard_rounded,
          primaryColor: const Color(0xFF2C296A),
          secondaryColor: const Color(0xFF5A56A8),
        );
      case 'friendPending':
        return SharePromoData(
          kind: SharePromoKind.friendPending,
          title: _normalizeVisibleText(
            state.title,
            fallback: 'Invitation en attente',
          ),
          subtitle: _normalizeVisibleText(
            state.message,
            fallback: 'Un partage est en cours.',
          ),
          ctaLabel: _normalizeVisibleText(
            state.ctaText,
            fallback: 'Relancer',
          ),
          icon: Icons.schedule_rounded,
          primaryColor: const Color(0xFF5A4E8E),
          secondaryColor: const Color(0xFF7B6FB3),
        );
      case 'specialCampaign':
        return SharePromoData(
          kind: SharePromoKind.specialCampaign,
          title: _normalizeVisibleText(
            state.title,
            fallback: 'Inviter un ami',
          ),
          subtitle: _normalizeVisibleText(
            state.message,
            fallback:
                'Aide un ami \u00E0 d\u00E9bloquer ses lots bonus avant minuit.',
          ),
          ctaLabel: _normalizeVisibleText(
            state.ctaText,
            fallback: 'Inviter un ami',
          ),
          icon: Icons.auto_awesome_rounded,
          primaryColor: const Color(0xFF9F2A63),
          secondaryColor: const Color(0xFFD34687),
        );
      default:
        return null;
    }
  }

  String _formatEuroAmount(double value) {
    final hasDecimals = value != value.truncateToDouble();
    if (!hasDecimals) {
      return '${value.toStringAsFixed(0)} €';
    }
    return '${value.toStringAsFixed(2).replaceAll('.', ',')} €';
  }

  /// Section "JEUX BONUS" : defis mensuels (attendance / merchant / fallback
  /// legacy restaurant), affiches sous "JEUX A LA UNE" dans des cartes
  /// dediees (BonusGameCardWidget) distinctes des jeux commerçants
  /// classiques. Masquee entierement si aucun defi actif (pas de titre, pas
  /// d'espace vide).
  /// Section "Bonus" : un seul mecanisme (assiduite, enseigne partenaire
  /// optionnelle) — plus de carrousel. La regle produit + la validation
  /// admin garantissent normalement un seul Bonus actif a la fois ; si un
  /// etat historique en base en expose plusieurs simultanement (avant la
  /// regle d'unicite), on n'affiche que le premier (tri par month puis
  /// challengeId, `start_date`/`created_at` ne sont pas exposes cote client)
  /// et on logge une anomalie au lieu de planter ou d'en afficher deux.
  /// Titre de section Home standard : grand espace avant (separation avec
  /// ce qui precede), petit espace apres (colle a son propre contenu). A
  /// utiliser pour tout nouveau titre de section plutot que de repeter le
  /// pattern SizedBox/Text/SizedBox a la main.
  List<Widget> _sectionHeader(
    BuildContext context,
    String title,
    Widget content,
  ) {
    return [
      const SizedBox(height: _homeSpaceBeforeTitle),
      Text(
        title,
        style: FlutterFlowTheme.of(context).titleLarge.override(
              font: GoogleFonts.interTight(
                fontWeight: FlutterFlowTheme.of(context).titleLarge.fontWeight,
                fontStyle: FlutterFlowTheme.of(context).titleLarge.fontStyle,
              ),
              fontSize: 20.0,
              letterSpacing: 0.0,
              fontWeight: FlutterFlowTheme.of(context).titleLarge.fontWeight,
              fontStyle: FlutterFlowTheme.of(context).titleLarge.fontStyle,
            ),
      ),
      const SizedBox(height: _homeSpaceAfterTitle),
      content,
    ];
  }

  /// Selectionne le defi "Bonus fidelite" actuellement actif parmi les
  /// etats charges (`_monthlyChallengeFuture`) : le seul avec
  /// `showCard == true`, ou le premier (trie par mois puis id) s'il y
  /// en a plusieurs (anomalie). Reutilisee par la carte Bonus fidelite
  /// (_buildBonusGamesZone) et le badge de rappel du header
  /// (_buildBonusReminderBadge) — meme source de donnees, une seule
  /// logique de selection, pas de nouvelle requete.
  MonthlyChallengeStateViewModel? _selectedActiveBonusState(
    List<MonthlyChallengeStateViewModel> states,
  ) {
    final visibleStates = states.where((state) => state.showCard).toList();
    if (visibleStates.isEmpty) {
      return null;
    }
    if (visibleStates.length == 1) {
      return visibleStates.first;
    }
    final sorted = [...visibleStates]..sort((a, b) {
        final byMonth = a.month.compareTo(b.month);
        return byMonth != 0 ? byMonth : a.challengeId.compareTo(b.challengeId);
      });
    return sorted.first;
  }

  void _scrollToBonusFideliteSection() {
    final sectionContext = _bonusFideliteSectionKey.currentContext;
    if (sectionContext == null) return;
    Scrollable.ensureVisible(
      sectionContext,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOutCubic,
      alignment: 0.1,
    );
  }

  Widget _buildBonusReminderBadge() {
    return FutureBuilder<List<MonthlyChallengeStateViewModel>>(
      future: _monthlyChallengeFuture,
      builder: (context, snapshot) {
        final states = snapshot.data ?? _latestMonthlyChallengeStates;
        final selected = _selectedActiveBonusState(states);
        if (selected == null) {
          return const SizedBox.shrink();
        }
        // Pastille ronde (diametre 36 = 2x l'offset -18.0 applique par le
        // Positioned parent) pour chevaucher symetriquement le bord haut
        // du corps scrollable. Bordure blanche pour rester lisible quel
        // que soit ce qu'il y a derriere (fond du header vs fond du
        // corps), meme principe que la photo commercant des cartes.
        return GestureDetector(
          onTap: _scrollToBonusFideliteSection,
          child: Container(
            width: 36.0,
            height: 36.0,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppStyles.gameCardBadgeColor,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2.0),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.18),
                  blurRadius: 6.0,
                  offset: const Offset(0.0, 2.0),
                ),
              ],
            ),
            child: Text(
              '${selected.activeDaysCount}/${selected.targetDays}',
              textAlign: TextAlign.center,
              style: FlutterFlowTheme.of(context).bodyMedium.override(
                    font: GoogleFonts.inter(fontWeight: FontWeight.w800),
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 11.0,
                    letterSpacing: 0.0,
                  ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBonusGamesZone() {
    return FutureBuilder<List<MonthlyChallengeStateViewModel>>(
      future: _monthlyChallengeFuture,
      builder: (context, snapshot) {
        final states = snapshot.data ?? _latestMonthlyChallengeStates;
        final selected = _selectedActiveBonusState(states);
        if (selected == null) {
          return const SizedBox.shrink();
        }

        final visibleStates = states.where((state) => state.showCard).toList();
        if (visibleStates.length > 1) {
          final sorted = [...visibleStates]..sort((a, b) {
              final byMonth = a.month.compareTo(b.month);
              return byMonth != 0
                  ? byMonth
                  : a.challengeId.compareTo(b.challengeId);
            });
          logFirebaseEvent('bonus_multiple_active_anomaly', parameters: {
            'count': visibleStates.length,
            'challenge_ids': sorted.map((state) => state.challengeId).join(','),
            'selected_challenge_id': sorted.first.challengeId,
          });
        }

        // Le helper _sectionHeader gere l'espacement AVANT/APRES le
        // titre : quand la section est masquee (SizedBox.shrink()
        // ci-dessus), aucun espace n'est consomme entre ses voisins
        // visibles. Voir _bonusZoneTrailingSpace pour la marge dediee
        // APRES la carte.
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ..._sectionHeader(
              context,
              'BONUS FIDÉLITÉ',
              BonusGameCardWidget(
                state: selected,
                onTap: () {
                  logFirebaseEvent('bonus_card_tap', parameters: {
                    'challenge_id': selected.challengeId,
                    'month': selected.month,
                    'qualified': selected.qualified,
                  });
                  showMonthlyChallengeDetails(context, selected);
                },
              ),
            ),
            const SizedBox(height: _bonusZoneTrailingSpace),
          ],
        );
      },
    );
  }

  String _readAnimationText(Map<String, dynamic> data, String key) {
    final value = data[key];
    return value is String ? value.trim() : '';
  }

  DateTime? _readAnimationDate(Map<String, dynamic> data, String key) {
    final value = data[key];
    if (value is DateTime) {
      return value;
    }
    if (value is Timestamp) {
      return value.toDate();
    }
    return null;
  }

  Future<void> _openAnimationDetails(String animationId) async {
    await context.pushNamed(
      'AnimationDetailPage',
      queryParameters: {
        'animationId': serializeParam(
          animationId,
          ParamType.String,
        ),
      }.withoutNulls,
      extra: <String, dynamic>{
        'animationId': animationId,
        kTransitionInfoKey: const TransitionInfo(
          hasTransition: true,
          transitionType: PageTransitionType.rightToLeft,
        ),
      },
    );
  }

  Widget _buildAnimationCard(
    BuildContext context, {
    required Future<void> Function() onTap,
    required String name,
    required String coverImage,
    required DateTime? endDate,
    bool isEnded = false,
  }) {
    return InkWell(
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      onTap: () async {
        await onTap();
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18.0),
        child: SizedBox(
          width: 248.0,
          height: 160.0,
          child: Stack(
            fit: StackFit.expand,
            children: [
              coverImage.isNotEmpty
                  ? ProxiplayNetworkImage(
                      imageUrl: coverImage,
                      fit: BoxFit.cover,
                    )
                  : Container(
                      color: FlutterFlowTheme.of(context).fieldBg,
                    ),
              if (isEnded)
                Container(color: Colors.black.withValues(alpha: 0.45)),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.04),
                      Colors.black.withValues(alpha: 0.72),
                    ],
                    stops: const [0.45, 1.0],
                  ),
                ),
              ),
              if (isEnded)
                Positioned(
                  top: 10.0,
                  right: 10.0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8.0, vertical: 4.0),
                    decoration: BoxDecoration(
                      color: const Color(0xFFA0134D),
                      borderRadius: BorderRadius.circular(20.0),
                    ),
                    child: const Text(
                      'Terminé',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 11.0,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: 14.0,
                right: 14.0,
                bottom: 12.0,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: FlutterFlowTheme.of(context).titleMedium.override(
                            font: GoogleFonts.interTight(
                              fontWeight: FontWeight.w700,
                              fontStyle: FlutterFlowTheme.of(context)
                                  .titleMedium
                                  .fontStyle,
                            ),
                            color: Colors.white,
                            letterSpacing: 0.0,
                          ),
                    ),
                    const SizedBox(height: 4.0),
                    Text(
                      endDate != null
                          ? isEnded
                              ? "Terminée le ${dateTimeFormat('dd/MM', endDate, locale: FFLocalizations.of(context).languageCode)}"
                              : "Jusqu'au ${dateTimeFormat('dd/MM', endDate, locale: FFLocalizations.of(context).languageCode)}"
                          : isEnded
                              ? 'Terminée'
                              : "Jusqu'au -",
                      style: FlutterFlowTheme.of(context).bodySmall.override(
                            font: GoogleFonts.inter(
                              fontWeight: FontWeight.w500,
                              fontStyle: FlutterFlowTheme.of(context)
                                  .bodySmall
                                  .fontStyle,
                            ),
                            color: Colors.white.withValues(alpha: 0.92),
                            letterSpacing: 0.0,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFinishedAnimationHomeCard(
    BuildContext context, {
    required String animationId,
    required String name,
    required String coverImage,
    required DateTime? endDate,
    String? winnerText,
  }) {
    return SizedBox(
      width: _computeHomeCardWidth(context),
      child: GameCardWidget(
        title: name,
        imageUrl: coverImage,
        storeName: 'Animation',
        city: '',
        prizeText: '​',
        endDateText: endDate != null
            ? "Terminée le ${dateTimeFormat('d/M/y', endDate, locale: FFLocalizations.of(context).languageCode)}"
            : 'Terminée',
        badgeText: 'Terminé',
        winnerText: winnerText,
        winnerMaxLines: 2,
        isFinished: true,
        fitContent: true,
        finishedInfoText: 'Animation terminée',
        imageHeight: AppStyles.finishedGameImageHeight,
        width: _computeHomeCardWidth(context),
        onTap: () async {
          await _openAnimationDetails(animationId);
        },
      ),
    );
  }

  Widget _buildFinishedAnimationInfoRow(
    BuildContext context,
    IconData icon,
    String text, {
    FontWeight? fontWeight,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1.0),
          child: Icon(icon, size: 18.0, color: const Color(0xFF26235C)),
        ),
        const SizedBox(width: 8.0),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: FlutterFlowTheme.of(context).bodySmall.override(
                  font: GoogleFonts.inter(
                    fontWeight: fontWeight ??
                        FlutterFlowTheme.of(context).bodySmall.fontWeight,
                    fontStyle: FlutterFlowTheme.of(context).bodySmall.fontStyle,
                  ),
                  color: const Color(0xFF26235C),
                  fontSize: AppStyles.gameCardBodySize,
                  letterSpacing: 0.0,
                ),
          ),
        ),
      ],
    );
  }

  /// [leadingGap] : quand fourni, le bloc gere lui-meme son espacement
  /// AVANT son contenu (aucun gap consomme s'il n'y a pas d'animation
  /// active) au lieu de l'ancienne marge fixe APRES son contenu. Reserve
  /// au nouvel appel de la Home "adult_standard" ; les autres appelants
  /// (variantes de Home non couvertes par ce chantier) gardent le
  /// comportement d'origine tant qu'ils ne passent pas ce parametre.
  Widget _buildActiveAnimationsSection(
    BuildContext context, {
    double? leadingGap,
    double? titleGap,
    bool restrictToAdultSafe = false,
  }) {
    Widget wrap(Widget child) {
      if (leadingGap != null) {
        // bottom: 20.0 — le bloc n'a aucune marge propre APRES son
        // contenu (contrairement au titre suivant, qui porte bien son
        // propre grand espace AVANT) : sans ca, la carte colle directement
        // a la section suivante. Meme valeur que _bonusZoneTrailingSpace,
        // pour un espacement coherent avec les autres blocs a carrousel
        // sans matelas propre.
        return Padding(
          padding: EdgeInsets.only(top: leadingGap, bottom: 20.0),
          child: child,
        );
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 15.0),
        child: child,
      );
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _activeAnimationsStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return wrap(
            _buildHomeCarouselError(
              error: snapshot.error,
              onRetry: () => setState(() {}),
            ),
          );
        }

        if (!snapshot.hasData) {
          return wrap(
            _buildHomeCarouselLoading(
              message: 'Chargement des animations...',
            ),
          );
        }

        final now = getCurrentTimestamp;
        final allDocs = snapshot.data!.docs;

        final activeAnimations = allDocs.where((doc) {
          final data = doc.data();
          final endDate = _readAnimationDate(data, 'end_date');
          final startDate = _readAnimationDate(data, 'start_date');
          if (endDate != null && !endDate.isAfter(now)) return false;
          if (startDate != null && startDate.isAfter(now)) return false;
          return true;
        }).toList();

        // Jeux "à scanner en boutique" (access_mode qr_only, un seul
        // commerçant) : même rubrique que les animations multi-commerçants,
        // simple filtre d'égalité sur `access_mode` donc pas besoin d'index
        // composite Firestore supplémentaire — le reste (hasWinner, dates,
        // visibilité mineur) est filtré côté client comme partout ailleurs
        // dans cette page.
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _qrOnlyGamesStream,
          builder: (context, qrGamesSnapshot) {
            final activeQrGames = (qrGamesSnapshot.data?.docs ?? const [])
                .map((doc) => GamesRecord.fromSnapshot(doc))
                .where((game) {
              if (game.hasWinner) return false;
              if (isGameHiddenFromPlayer(game.snapshotData)) return false;
              if (restrictToAdultSafe && game.prohibitedForMinors) {
                return false;
              }
              // Pas _isGameVisibleForPlayer ici : ce filtre exclut
              // désormais explicitement les jeux qr_only puisqu'il sert
              // aux carrousels généralistes. On applique directement la
              // même logique de visibilité date/animation, sans exclure
              // qr_only (c'est justement ce qu'on liste ici).
              return isPlayerHomeGameVisible(
                now: now,
                animationId: game.animationId,
                startDate: game.startDate,
                endDate: game.endDate,
              );
            }).toList();

            final entries = <_ActiveShowcaseEntry>[
              ...activeAnimations.map((doc) {
                final data = doc.data();
                return _ActiveShowcaseEntry(
                  sortDate: _readAnimationDate(data, 'end_date') ??
                      DateTime.fromMillisecondsSinceEpoch(0),
                  builder: () => _buildAnimationCard(
                    context,
                    name: _readAnimationText(data, 'name').isNotEmpty
                        ? _readAnimationText(data, 'name')
                        : 'Animation',
                    coverImage: _readAnimationText(data, 'cover_image'),
                    endDate: _readAnimationDate(data, 'end_date'),
                    onTap: () => _openAnimationDetails(doc.id),
                  ),
                );
              }),
              ...activeQrGames.map((game) {
                return _ActiveShowcaseEntry(
                  sortDate:
                      game.endDate ?? DateTime.fromMillisecondsSinceEpoch(0),
                  builder: () => _buildAnimationCard(
                    context,
                    name: game.name.isNotEmpty ? game.name : 'Jeu',
                    coverImage: game.photo,
                    endDate: game.endDate,
                    onTap: () => _openGameDetails(game),
                  ),
                );
              }),
            ]..sort((a, b) => a.sortDate.compareTo(b.sortDate));

            if (entries.isEmpty) {
              return const SizedBox.shrink();
            }

            return wrap(
              Container(
                width: double.infinity,
                decoration: const BoxDecoration(),
                child: Column(
                  mainAxisSize: MainAxisSize.max,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsetsDirectional.only(
                        start: _homeSectionTitleLeftInset,
                        bottom: titleGap ?? 16.0,
                      ),
                      child: Text(
                        'JEUX À SCANNER',
                        style: FlutterFlowTheme.of(context).titleLarge.override(
                              font: GoogleFonts.interTight(
                                fontWeight: FlutterFlowTheme.of(context)
                                    .titleLarge
                                    .fontWeight,
                                fontStyle: FlutterFlowTheme.of(context)
                                    .titleLarge
                                    .fontStyle,
                              ),
                              fontSize: 20.0,
                              letterSpacing: 0.0,
                              fontWeight: FlutterFlowTheme.of(context)
                                  .titleLarge
                                  .fontWeight,
                              fontStyle: FlutterFlowTheme.of(context)
                                  .titleLarge
                                  .fontStyle,
                            ),
                      ),
                    ),
                    SizedBox(
                      width: double.infinity,
                      height: 160.0,
                      child: ListView.separated(
                        padding: EdgeInsets.zero,
                        primary: false,
                        scrollDirection: Axis.horizontal,
                        itemCount: entries.length,
                        separatorBuilder: (_, __) =>
                            const SizedBox(width: 10.0),
                        itemBuilder: (context, index) =>
                            entries[index].builder(),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildTopDynamicZone(BuildContext context) {
    return AuthUserStreamWidget(
      builder: (context) {
        // Parties du jour plus reserve bonus (1.1.4) : la banniere « plus de
        // chances » n'apparait que si aucune des deux ne reste.
        final remainingPart = playablePartsCount(
          dailyRemaining: getSafeRemainingPart(
            currentUserDocument,
            triggerRepair: true,
            source: 'home_joueur',
          ),
          bonusPart: currentUserDocument?.bonusPart ?? 0,
        );
        final hasRemainingPart = remainingPart > 0;
        final hasNoRemainingPart = remainingPart <= 0;
        // Derniere partie jouee : l'etat de la banniere est relu tout de
        // suite, sans attendre un rafraichissement de l'accueil.
        if (currentUserDocument != null &&
            !isGuestOrAnonymous &&
            _inviteBannerRefresh.onPlaysChanged(
              uid: currentUserUid,
              playableParts: remainingPart,
              loadedForUid: _sharePromoRequestUid,
            )) {
          _reloadSharePromoStateAfterBuild();
        }

        // Espacement AVANT le titre gere ici (pas de marge externe sur la
        // Column parente) : quand la section est masquee, aucun espace
        // n'est consomme entre ses voisins visibles.
        // Bonus de parrainage : affiche tant qu'il est valide, chances
        // restantes ou non.
        if (shouldShowReferralBonusBanner(
          currentUserDocument?.allGamesAccessUntil,
          getCurrentTimestamp,
        )) {
          return const SharePromoBanner(
            data: SharePromoData(
              kind: SharePromoKind.specialCampaign,
              title: 'Bonus parrainage actif',
              subtitle: 'Tu peux jouer à tous les jeux jusqu\'à minuit.',
              icon: Icons.auto_awesome_rounded,
              primaryColor: Color(0xFFF5F6FB),
              secondaryColor: Color(0xFF2C2F5B),
              titleColor: Color(0xFF2C2F5B),
              subtitleColor: Color(0xFF2C2F5B),
              iconBackgroundColor: Color(0xFFEAEFFD),
              iconColor: Color(0xFF2C2F5B),
            ),
          );
        }

        // Plus aucune partie (ni du jour, ni bonus), hors bonus de
        // parrainage : popup « À demain ! », une fois par jour au plus.
        if (hasNoRemainingPart &&
            currentUserDocument != null &&
            !isGuestOrAnonymous) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(presentOutOfPlaysPopupIfNeeded(context));
          });
        }

        if (hasRemainingPart) {
          return const SizedBox.shrink();
        }

        if (hasNoRemainingPart) {
          // Pilotable depuis app_config/share_promo (enabled/isDraft/dates,
          // cf. getSharePromoState côté backend) sans nouvelle release :
          // bannière promotionnelle, donc fail-closed — seul un
          // showBanner=true confirmé par le serveur l'affiche. Tant que la
          // config n'a pas encore été chargée avec succès (demarrage,
          // chargement en cours, erreur reseau), snapshot.data et
          // _latestSharePromoState restent tous deux null -> bannière
          // masquée par defaut.
          return FutureBuilder<SharePromoStateViewModel?>(
            future: _sharePromoFuture,
            builder: (context, snapshot) {
              final sharePromoState = snapshot.data ?? _latestSharePromoState;
              if (!shouldShowHomeInviteBanner(sharePromoState)) {
                return const SizedBox.shrink();
              }

              return SharePromoBanner(
                data: SharePromoData(
                  kind: SharePromoKind.lowRemainingPlaysInvite,
                  title: '',
                  subtitle:
                      'Aide un ami à découvrir Proxiplay et joue à tous les jeux jusqu\'à minuit.',
                  ctaLabel: 'Inviter un ami',
                  icon: Icons.volunteer_activism_rounded,
                  primaryColor: const Color(0xFFF5F6FB),
                  secondaryColor: const Color(0xFFA0134D),
                  titleColor: const Color(0xFF2C2F5B),
                  subtitleColor: const Color(0xFF2C2F5B),
                  buttonColor: const Color(0xFF2C2F5B),
                  buttonTextColor: Colors.white,
                  iconBackgroundColor: const Color(0xFFF7E6EE),
                  iconColor: const Color(0xFFA0134D),
                  animateCta: true,
                ),
                onTap: () {
                  _showSharePromoSheet();
                },
              );
            },
          );
        }

        return const SizedBox.shrink();
      },
    );
  }

  Widget _buildRecentWinnersZone() {
    context.watch<FFAppState>();
    final messages = FFAppState().globalTickerMessages;
    if (messages.isEmpty) {
      return const SizedBox.shrink();
    }
    // Le ticker s'affiche tout en haut de la Home (avant "JEUX A LA
    // UNE"), sous la zone dynamique (bonus de parrainage) qui est vide
    // la plupart du temps : il porte donc lui-meme le grand espace de
    // separation habituel avant son contenu. Petite marge dediee APRES
    // (5px) en plus du _homeSpaceBeforeTitle porte par "JEUX A LA UNE".
    return Padding(
      padding: const EdgeInsets.only(top: _homeSpaceBeforeTitle, bottom: 5.0),
      child: RecentWinnersTicker(messages: messages),
    );
  }

  // Bloc permanent "Parrainer un commercant", en bas de Home, apres les
  // jeux -- contenu secondaire, jamais une popup, jamais affiche a chaque
  // ouverture (c'est un bloc de contenu, pas un dialog). Reutilise
  // SharePromoBanner (meme composant que le bonus de parrainage joueur)
  // pour rester coherent avec le style graphique existant. Fail-closed :
  // masque tant que app_config/merchant_referral.enabled n'est pas
  // confirme a true par le serveur (config pas chargee, en cours de
  // chargement ou erreur -> masque, sans espace reserve).
  Widget _buildMerchantReferralZone(BuildContext context) {
    return FutureBuilder<bool?>(
      future: _merchantReferralEnabledFuture,
      builder: (context, snapshot) {
        if (!shouldShowMerchantReferralBanner(snapshot.data)) {
          return const SizedBox.shrink();
        }

        return Padding(
          padding: const EdgeInsets.only(top: 24.0),
          child: _buildMerchantReferralCard(context),
        );
      },
    );
  }

  Widget _buildMerchantReferralCard(BuildContext context) {
    const navy = Color(0xFF2C2F5B);
    const cardBackground = Color(0xFFFAFBFF);
    const secondaryText = Color(0xFF667085);
    const raspberry = Color(0xFFD64073);
    final theme = FlutterFlowTheme.of(context);

    return Semantics(
      container: true,
      button: true,
      label:
          'Parrainez un commerçant et recevez 50 euros en bons cadeaux après son premier abonnement réglé et la validation du parrainage.',
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            color: cardBackground,
            borderRadius: BorderRadius.circular(24.0),
            border: Border.all(color: navy.withValues(alpha: 0.08)),
            boxShadow: [
              BoxShadow(
                color: navy.withValues(alpha: 0.06),
                blurRadius: 14.0,
                offset: const Offset(0.0, 5.0),
              ),
            ],
          ),
          child: InkWell(
            onTap: () {
              context.pushNamed(ParrainageCommercantPageWidget.routeName);
            },
            borderRadius: BorderRadius.circular(24.0),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 96.0),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(
                    20.0, 16.0, 14.0, 16.0),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Parrainez un commerçant',
                            style: theme.titleMedium.override(
                              font: GoogleFonts.interTight(
                                fontWeight: FontWeight.w800,
                                fontStyle: theme.titleMedium.fontStyle,
                              ),
                              color: navy,
                              letterSpacing: 0.0,
                              fontWeight: FontWeight.w800,
                              fontStyle: theme.titleMedium.fontStyle,
                            ),
                          ),
                          const SizedBox(height: 5.0),
                          Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '50 € en bons cadeaux',
                                  style: GoogleFonts.interTight(
                                    color: raspberry,
                                    fontSize: 19.0,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const TextSpan(
                                    text:
                                        ' après le premier abonnement réglé et validation.'),
                              ],
                            ),
                            style: theme.bodyMedium.override(
                              font: GoogleFonts.inter(
                                fontWeight: FontWeight.w500,
                                fontStyle: theme.bodyMedium.fontStyle,
                              ),
                              color: secondaryText,
                              letterSpacing: 0.0,
                              fontWeight: FontWeight.w500,
                              fontStyle: theme.bodyMedium.fontStyle,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8.0),
                    Icon(
                      Icons.arrow_forward_rounded,
                      color: raspberry,
                      size: 22.0,
                      semanticLabel: 'Ouvrir le parrainage commerçant',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Bandeau publicitaire Home (vendu en direct par ProxiPlay, pas AdMob),
  // place juste apres le carrousel "JEUX A LA UNE" dans les 3 variantes de
  // Home -- les jeux restent le tout premier contenu visible, la pub reste
  // secondaire. Fail-closed comme le bloc parrainage commercant : toute
  // config absente/desactivee/hors fenetre masque le bandeau sans espace
  // reserve.
  Widget _buildAdHomeBannerZone(BuildContext context) {
    return AdBannerZone(
      placement: 'home_banner',
      configFuture: _adHomeBannerFuture,
      service: _adSystemService,
      trailingSpace: 16.0,
    );
  }

  Widget _buildAdHomeReferralBannerZone(BuildContext context) {
    return AdBannerZone(
      placement: 'home_banner_referral',
      configFuture: _adHomeReferralBannerFuture,
      service: _adSystemService,
    );
  }

  String _normalizeVisibleText(String? value, {required String fallback}) {
    final source = (value == null || value.trim().isEmpty) ? fallback : value;
    return source
        .replaceAllMapped(
          RegExp(r'\\u([0-9A-Fa-f]{4})'),
          (match) => String.fromCharCode(
            int.parse(match.group(1)!, radix: 16),
          ),
        )
        .replaceAll('gagnÃƒ©', 'gagn\u00E9')
        .replaceAll('RÃƒ©', 'R\u00E9')
        .replaceAll('rÃƒ©', 'r\u00E9')
        .replaceAll('Ãƒ©', '\u00E9')
        .replaceAll('Ãƒ¨', '\u00E8')
        .replaceAll('Ãƒª', '\u00EA')
        .replaceAll('Ãƒ«', '\u00EB')
        .replaceAll('Ãƒ ', '\u00E0')
        .replaceAll('Ãƒ ', '\u00E0')
        .replaceAll('Ãƒ¢', '\u00E2')
        .replaceAll('Ãƒ®', '\u00EE')
        .replaceAll('Ãƒ´', '\u00F4')
        .replaceAll('Ãƒ¹', '\u00F9')
        .replaceAll('Ãƒ»', '\u00FB')
        .replaceAll('Ãƒ§', '\u00E7')
        .replaceAll('Ã¢â‚¬â„¢', "'")
        .replaceAll('Ã¢â‚¬Ëœ', "'")
        .replaceAll('Ã¢â‚¬Å“', '"')
        .replaceAll('Ã¢â‚¬Â', '"')
        .replaceAll('Ã¢â‚¬Â¦', '...')
        .replaceAll('Ã¢â‚¬â€œ', '-')
        .replaceAll('Ã¢â‚¬â€', '-')
        .replaceAll('Ã¢â€š¬', '\u20AC')
        .replaceAllMapped(
          RegExp(r'\\bdachat\\b', caseSensitive: false),
          (match) => match.group(0)!.startsWith('D') ? "D'achat" : "d'achat",
        )
        .replaceAll('\uFFFD', '')
        .trim();
  }

  String _resolveShareLink(Map<String, dynamic> response) {
    final inviteCode = (response['inviteCode'] as String?)?.trim();
    final responseShareLink = (response['shareLink'] as String?)?.trim();
    final responseReferralCode =
        extractReferralCodeFromUri(Uri.tryParse(responseShareLink ?? ''));
    return buildReferralShareLink(inviteCode ?? responseReferralCode);
  }

  Future<Map<String, String>> _buildSharePromoPayload(String channel) async {
    final response = await _sharePromoService.createReferral(
      shareChannel: channel,
    );
    final shareLink = _resolveShareLink(response);
    final referralCode = extractReferralCodeFromUri(Uri.tryParse(shareLink));
    return {
      'shareLink': shareLink,
      // The server says whether a referral game runs: the friend is then told
      // the inviter earns a draw ticket, not the "until midnight" access.
      'shareText': buildReferralInviteMessage(
        referralGameActive: referralGameActiveFrom(response),
        referralCode: referralCode,
      ),
    };
  }

  Future<void> _copyShareText(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
  }

  Future<void> _showSharePromoSheet() async {
    final payload = await _buildSharePromoPayload('native_share');
    final shareText = payload['shareText'] ?? buildAppShareText();

    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            duration: Duration(milliseconds: 1200),
            content: Text('Ouverture du partage...'),
          ),
        );
    }

    try {
      final box = context.findRenderObject() as RenderBox?;
      await Share.share(
        shareText,
        subject: 'Inviter un ami sur ProxiPlay',
        sharePositionOrigin:
            box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      );
    } catch (_) {
      await _copyShareText(shareText);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Partage natif indisponible. Le message a \\u00E9t\\u00E9 copi\\u00E9 dans le presse-papiers.',
          ),
        ),
      );
    }
  }

  Future<void> _submitSearch() async {
    final query = _model.textController.text.trim();
    if (query.isEmpty) {
      setState(() {
        _model.simpleSearchResults = [];
        _model.searchActive = false;
      });
      return;
    }

    await queryGamesRecordOnce()
        .then(
          (records) => _model.simpleSearchResults = TextSearch(
            records
                .map(
                  (record) => TextSearchItem.fromTerms(record, [
                    record.name,
                    record.enseigneName,
                    record.description,
                  ]),
                )
                .toList(),
          ).search(query).map((r) => r.object).take(20).toList(),
        )
        .onError((_, __) => _model.simpleSearchResults = []);

    if (!mounted) {
      return;
    }
    setState(() {
      _model.searchActive = true;
    });
  }

  Widget _buildSearchBar(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: FlutterFlowTheme.of(context).fieldBg,
        borderRadius: BorderRadius.circular(12.0),
        border: Border.all(
          color: FlutterFlowTheme.of(context).alternate,
          width: 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(8.0, 8.0, 8.0, 8.0),
        child: Row(
          children: [
            Icon(
              Icons.search_rounded,
              color: FlutterFlowTheme.of(context).primaryText,
              size: 24.0,
            ),
            Expanded(
              child: TextFormField(
                controller: _model.textController,
                focusNode: _model.textFieldFocusNode,
                onFieldSubmitted: (_) async => _submitSearch(),
                autofocus: false,
                obscureText: false,
                decoration: const InputDecoration(
                  alignLabelWithHint: false,
                  hintText: 'Rechercher un jeu',
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  errorBorder: InputBorder.none,
                  focusedErrorBorder: InputBorder.none,
                ),
                style: FlutterFlowTheme.of(context).bodyMedium.override(
                      font: GoogleFonts.inter(
                        fontWeight:
                            FlutterFlowTheme.of(context).bodyMedium.fontWeight,
                        fontStyle:
                            FlutterFlowTheme.of(context).bodyMedium.fontStyle,
                      ),
                      color: FlutterFlowTheme.of(context).fieldText,
                      letterSpacing: 0.0,
                      fontWeight:
                          FlutterFlowTheme.of(context).bodyMedium.fontWeight,
                      fontStyle:
                          FlutterFlowTheme.of(context).bodyMedium.fontStyle,
                    ),
                textAlign: TextAlign.start,
                validator: _model.textControllerValidator.asValidator(context),
              ),
            ),
            if (_model.searchActive ||
                _model.textController.text.trim().isNotEmpty)
              InkWell(
                onTap: () {
                  safeSetState(() {
                    _model.textController?.clear();
                    _model.simpleSearchResults = [];
                    _model.searchActive = false;
                  });
                },
                child: Icon(
                  Icons.cancel_outlined,
                  color: FlutterFlowTheme.of(context).primary,
                  size: 24.0,
                ),
              ),
          ].divide(const SizedBox(width: 8.0)),
        ),
      ),
    );
  }

  Future<void> _handleSharePromoTap(SharePromoData data) async {
    if (data.kind == SharePromoKind.rewardAvailable) {
      context.pushNamed(LotsJoueurPageWidget.routeName);
      return;
    }
    await _showSharePromoSheet();
  }

  Widget _buildHomeSkeletonLoader(BuildContext context) {
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        20.0,
        30.0,
        20.0,
        ProxiPlayLayout.bottomNavHeight(context) + 20.0,
      ),
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        itemCount: 7,
        separatorBuilder: (_, __) => const SizedBox(height: 12.0),
        itemBuilder: (context, index) {
          return Container(
            height: AppStyles.gameCardHeight,
            decoration: BoxDecoration(
              color: FlutterFlowTheme.of(context).fieldBg,
              borderRadius: BorderRadius.circular(16.0),
            ),
            child: Row(
              children: [
                Container(
                  width: 110.0,
                  margin: const EdgeInsets.all(10.0),
                  decoration: BoxDecoration(
                    color: FlutterFlowTheme.of(context).alternate,
                    borderRadius: BorderRadius.circular(12.0),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                        0.0, 14.0, 14.0, 14.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: double.infinity,
                          height: 16.0,
                          decoration: BoxDecoration(
                            color: FlutterFlowTheme.of(context).alternate,
                            borderRadius: BorderRadius.circular(8.0),
                          ),
                        ),
                        const SizedBox(height: 10.0),
                        Container(
                          width: 150.0,
                          height: 12.0,
                          decoration: BoxDecoration(
                            color: FlutterFlowTheme.of(context).alternate,
                            borderRadius: BorderRadius.circular(8.0),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _refreshHomeContent() async {
    await refreshCurrentUserDocument();
    // A PagingController does not own the Firestore subscriptions that feed
    // its live pages. Stop those first, then ask each carousel for a fresh
    // first page; otherwise every pull-to-refresh leaves prior listeners
    // active in the background.
    await _model.cancelHomeGamePagingSubscriptions();
    _sharePromoFuture = _loadSharePromoState();
    _merchantReferralEnabledFuture = _loadMerchantReferralEnabled();
    _adHomeBannerFuture = _loadAdHomeBannerConfig();
    _adHomeReferralBannerFuture = _loadAdHomeReferralBannerConfig();
    // Relit le dernier jeu de parrainage tiré : un masquage depuis l'Admin
    // est pris en compte au rafraîchissement (1.1.5, point 13).
    _lastDrawnReferralGameFuture = null;
    // Vider les caches d'enseignes pour forcer le rechargement des données fraîches.
    _featuredEnseignesSectionCache.clear();
    _endingSoonEnseignesSectionCache.clear();
    _newGamesEnseignesSectionCache.clear();
    _recentlyEndedGamesStream = _createRecentlyEndedGamesStream();
    if (mounted) {
      safeSetState(() {});
    }
    final controllers = <PagingController<DocumentSnapshot?, GamesRecord>?>[
      _model.listViewPagingController2,
      _model.listViewPagingController3,
      _model.listViewPagingController4,
      _model.listViewPagingController5,
      _model.listViewPagingController6,
      _model.listViewPagingController7,
      _model.listViewPagingController8,
      _model.listViewPagingController9,
      _model.listViewPagingController10,
    ];
    for (final controller in controllers) {
      controller?.refresh();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state != AppLifecycleState.resumed) return;
    if (_isRefreshingOnResume) return;
    final now = DateTime.now();
    if (_lastResumeRefresh != null &&
        now.difference(_lastResumeRefresh!) < const Duration(minutes: 5)) {
      return;
    }
    _lastResumeRefresh = now;
    _isRefreshingOnResume = true;
    _refreshHomeContent().whenComplete(() {
      _isRefreshingOnResume = false;
    });
  }

  @override
  void dispose() {
    _activeReferralGamesSubscription?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _model.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The opening interstitial belongs to the player Home only.
    return OpenAdGate(
      signedIn: !isGuestOrAnonymous && currentUserUid.isNotEmpty,
      child: Builder(builder: _buildHomeContent),
    );
  }

  Widget _buildHomeContent(BuildContext context) {
    if (!_homeDataReady) {
      return Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          top: true,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ProxiplayLoadingLogo(size: 110.0),
                const SizedBox(height: 16.0),
                Text(
                  'Recherche des jeux disponibles...',
                  textAlign: TextAlign.center,
                  style: FlutterFlowTheme.of(context).bodyMedium.override(
                        font: GoogleFonts.inter(
                          fontWeight: FontWeight.w500,
                          fontStyle:
                              FlutterFlowTheme.of(context).bodyMedium.fontStyle,
                        ),
                        color: const Color(0xFF6F6A8E),
                        fontSize: 14.0,
                        letterSpacing: 0.0,
                        fontWeight: FontWeight.w500,
                        fontStyle:
                            FlutterFlowTheme.of(context).bodyMedium.fontStyle,
                      ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: () {
        FocusScope.of(context).unfocus();
        FocusManager.instance.primaryFocus?.unfocus();
      },
      child: PopScope(
        canPop: false,
        child: Scaffold(
          key: scaffoldKey,
          resizeToAvoidBottomInset: false,
          backgroundColor: FlutterFlowTheme.of(context).primaryBackground,
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(100.0),
            child: AppBar(
              backgroundColor: Colors.transparent,
              elevation: 0.0,
              scrolledUnderElevation: 0.0,
              shadowColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              automaticallyImplyLeading: false,
              actions: const [],
              flexibleSpace: FlexibleSpaceBar(
                title: Align(
                  alignment: const AlignmentDirectional(0.0, 1.0),
                  child: wrapWithModel(
                    model: _model.appBarJoueurModel,
                    updateCallback: () => safeSetState(() {}),
                    child: const AppBarJoueurWidget(),
                  ),
                ),
                background: const SizedBox.shrink(),
                centerTitle: true,
                expandedTitleScale: 1.0,
                titlePadding: const EdgeInsetsDirectional.fromSTEB(
                    20.0, 30.0, 20.0, 10.0),
              ),
            ),
          ),
          body: Stack(
            // Clip.none : la pastille de rappel "Bonus fidelite" doit
            // pouvoir chevaucher le bord haut du corps scrollable pour
            // etre "a cheval" entre le header (fixe) et le corps de l'app.
            clipBehavior: Clip.none,
            children: [
              SafeArea(
                top: false,
                child: Container(
                  height: double.infinity,
                  decoration: BoxDecoration(
                    image: DecorationImage(
                      fit: BoxFit.cover,
                      image: Image.asset(
                        'assets/images/Background.png',
                      ).image,
                    ),
                  ),
                  child: Stack(
                    children: [
                      Container(
                        height: double.infinity,
                        decoration: const BoxDecoration(),
                        child: Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                              20.0, 0.0, 20.0, 100.0),
                          child: Column(
                            mainAxisSize: MainAxisSize.max,
                            mainAxisAlignment: MainAxisAlignment.start,
                            children: [
                              if (_model.searchActive)
                                Expanded(
                                  child: Container(
                                    width: double.infinity,
                                    decoration: const BoxDecoration(),
                                    child: Builder(
                                      builder: (context) {
                                        final search = _model
                                            .simpleSearchResults
                                            .where(_isGameVisibleForPlayer)
                                            .toList();
                                        if (search.isEmpty) {
                                          return const ListEmptyComponentWidget(
                                            title: 'Liste vide',
                                            description:
                                                'Aucun jeux pour le moment',
                                          );
                                        }

                                        return ListView.separated(
                                          padding: EdgeInsets.zero,
                                          scrollDirection: Axis.vertical,
                                          itemCount: search.length,
                                          separatorBuilder: (_, __) =>
                                              const SizedBox(height: 10.0),
                                          itemBuilder: (context, searchIndex) {
                                            final searchItem =
                                                search[searchIndex];
                                            return Container(
                                              decoration: BoxDecoration(
                                                color:
                                                    FlutterFlowTheme.of(context)
                                                        .secondaryBackground,
                                                borderRadius:
                                                    BorderRadius.circular(20.0),
                                              ),
                                              child: StreamBuilder<
                                                  EnseignesRecord>(
                                                stream:
                                                    EnseignesRecord.getDocument(
                                                        searchItem.enseigneId!),
                                                builder: (context, snapshot) {
                                                  // Customize what your widget looks like when it's loading.
                                                  if (!snapshot.hasData) {
                                                    return const SizedBox
                                                        .shrink();
                                                  }

                                                  final rowEnseignesRecord =
                                                      snapshot.data!;

                                                  return InkWell(
                                                    splashColor:
                                                        Colors.transparent,
                                                    focusColor:
                                                        Colors.transparent,
                                                    hoverColor:
                                                        Colors.transparent,
                                                    highlightColor:
                                                        Colors.transparent,
                                                    onTap: () async {
                                                      context.pushNamed(
                                                        JeuDetailJoueurPageWidget
                                                            .routeName,
                                                        queryParameters: {
                                                          'gameDoc':
                                                              serializeParam(
                                                            searchItem,
                                                            ParamType.Document,
                                                          ),
                                                          'enseigneDoc':
                                                              serializeParam(
                                                            rowEnseignesRecord,
                                                            ParamType.Document,
                                                          ),
                                                        }.withoutNulls,
                                                        extra: <String,
                                                            dynamic>{
                                                          'gameDoc': searchItem,
                                                          'enseigneDoc':
                                                              rowEnseignesRecord,
                                                          'source':
                                                              'home_search',
                                                          kTransitionInfoKey:
                                                              const TransitionInfo(
                                                            hasTransition: true,
                                                            transitionType:
                                                                PageTransitionType
                                                                    .fade,
                                                          ),
                                                        },
                                                      );
                                                    },
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.max,
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .center,
                                                      children: [
                                                        Expanded(
                                                          flex: 1,
                                                          child: Container(
                                                            height: 130.0,
                                                            decoration:
                                                                const BoxDecoration(),
                                                            child: ClipRRect(
                                                              borderRadius:
                                                                  BorderRadius
                                                                      .circular(
                                                                          8.0),
                                                              child:
                                                                  ProxiplayNetworkImage(
                                                                imageUrl:
                                                                    searchItem
                                                                        .photo,
                                                                fit: BoxFit
                                                                    .cover,
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                        Expanded(
                                                          flex: 2,
                                                          child: Padding(
                                                            padding:
                                                                const EdgeInsetsDirectional
                                                                    .fromSTEB(
                                                                    10.0,
                                                                    0.0,
                                                                    0.0,
                                                                    0.0),
                                                            child: Column(
                                                              mainAxisSize:
                                                                  MainAxisSize
                                                                      .max,
                                                              mainAxisAlignment:
                                                                  MainAxisAlignment
                                                                      .start,
                                                              crossAxisAlignment:
                                                                  CrossAxisAlignment
                                                                      .start,
                                                              children: [
                                                                Text(
                                                                  searchItem
                                                                      .name,
                                                                  style: FlutterFlowTheme.of(
                                                                          context)
                                                                      .bodyMedium
                                                                      .override(
                                                                        font: GoogleFonts
                                                                            .inter(
                                                                          fontWeight:
                                                                              FontWeight.w600,
                                                                          fontStyle: FlutterFlowTheme.of(context)
                                                                              .bodyMedium
                                                                              .fontStyle,
                                                                        ),
                                                                        letterSpacing:
                                                                            0.0,
                                                                        fontWeight:
                                                                            FontWeight.w600,
                                                                        fontStyle: FlutterFlowTheme.of(context)
                                                                            .bodyMedium
                                                                            .fontStyle,
                                                                      ),
                                                                ),
                                                                Column(
                                                                  mainAxisSize:
                                                                      MainAxisSize
                                                                          .max,
                                                                  mainAxisAlignment:
                                                                      MainAxisAlignment
                                                                          .spaceEvenly,
                                                                  children: [
                                                                    Row(
                                                                      mainAxisSize:
                                                                          MainAxisSize
                                                                              .max,
                                                                      children: [
                                                                        Icon(
                                                                          Icons
                                                                              .store_sharp,
                                                                          color:
                                                                              FlutterFlowTheme.of(context).primaryText,
                                                                          size:
                                                                              18.0,
                                                                        ),
                                                                        Text(
                                                                          rowEnseignesRecord
                                                                              .name,
                                                                          style: FlutterFlowTheme.of(context)
                                                                              .bodySmall
                                                                              .override(
                                                                                font: GoogleFonts.inter(
                                                                                  fontWeight: FlutterFlowTheme.of(context).bodySmall.fontWeight,
                                                                                  fontStyle: FlutterFlowTheme.of(context).bodySmall.fontStyle,
                                                                                ),
                                                                                letterSpacing: 0.0,
                                                                                fontWeight: FlutterFlowTheme.of(context).bodySmall.fontWeight,
                                                                                fontStyle: FlutterFlowTheme.of(context).bodySmall.fontStyle,
                                                                              ),
                                                                        ),
                                                                      ],
                                                                    ),
                                                                    Row(
                                                                      mainAxisSize:
                                                                          MainAxisSize
                                                                              .max,
                                                                      children: [
                                                                        Icon(
                                                                          Icons
                                                                              .location_on_sharp,
                                                                          color:
                                                                              FlutterFlowTheme.of(context).primaryText,
                                                                          size:
                                                                              18.0,
                                                                        ),
                                                                        Text(
                                                                          rowEnseignesRecord
                                                                              .city,
                                                                          style: FlutterFlowTheme.of(context)
                                                                              .bodySmall
                                                                              .override(
                                                                                font: GoogleFonts.inter(
                                                                                  fontWeight: FlutterFlowTheme.of(context).bodySmall.fontWeight,
                                                                                  fontStyle: FlutterFlowTheme.of(context).bodySmall.fontStyle,
                                                                                ),
                                                                                letterSpacing: 0.0,
                                                                                fontWeight: FlutterFlowTheme.of(context).bodySmall.fontWeight,
                                                                                fontStyle: FlutterFlowTheme.of(context).bodySmall.fontStyle,
                                                                              ),
                                                                        ),
                                                                      ],
                                                                    ),
                                                                    Row(
                                                                      mainAxisSize:
                                                                          MainAxisSize
                                                                              .max,
                                                                      children: [
                                                                        FaIcon(
                                                                          FontAwesomeIcons
                                                                              .piggyBank,
                                                                          color:
                                                                              FlutterFlowTheme.of(context).primaryText,
                                                                          size:
                                                                              18.0,
                                                                        ),
                                                                        Text(
                                                                          ' Valeur : ',
                                                                          style: FlutterFlowTheme.of(context)
                                                                              .bodySmall
                                                                              .override(
                                                                                font: GoogleFonts.inter(
                                                                                  fontWeight: FlutterFlowTheme.of(context).bodySmall.fontWeight,
                                                                                  fontStyle: FlutterFlowTheme.of(context).bodySmall.fontStyle,
                                                                                ),
                                                                                letterSpacing: 0.0,
                                                                                fontWeight: FlutterFlowTheme.of(context).bodySmall.fontWeight,
                                                                                fontStyle: FlutterFlowTheme.of(context).bodySmall.fontStyle,
                                                                              ),
                                                                        ),
                                                                        Text(
                                                                          searchItem.prizeValue == 0
                                                                              ? 'Gains instantan\u00E9s'
                                                                              : '${searchItem.prizeValue.toString()} \u20AC',
                                                                          style: FlutterFlowTheme.of(context)
                                                                              .bodySmall
                                                                              .override(
                                                                                font: GoogleFonts.inter(
                                                                                  fontWeight: FlutterFlowTheme.of(context).bodySmall.fontWeight,
                                                                                  fontStyle: FlutterFlowTheme.of(context).bodySmall.fontStyle,
                                                                                ),
                                                                                letterSpacing: 0.0,
                                                                                fontWeight: FlutterFlowTheme.of(context).bodySmall.fontWeight,
                                                                                fontStyle: FlutterFlowTheme.of(context).bodySmall.fontStyle,
                                                                              ),
                                                                        ),
                                                                      ],
                                                                    ),
                                                                    Row(
                                                                      mainAxisSize:
                                                                          MainAxisSize
                                                                              .max,
                                                                      children: [
                                                                        Icon(
                                                                          Icons
                                                                              .calendar_month,
                                                                          color:
                                                                              FlutterFlowTheme.of(context).primaryText,
                                                                          size:
                                                                              18.0,
                                                                        ),
                                                                        Text(
                                                                          ' Valable jusqu\'au : ',
                                                                          style: FlutterFlowTheme.of(context)
                                                                              .bodySmall
                                                                              .override(
                                                                                font: GoogleFonts.inter(
                                                                                  fontWeight: FlutterFlowTheme.of(context).bodySmall.fontWeight,
                                                                                  fontStyle: FlutterFlowTheme.of(context).bodySmall.fontStyle,
                                                                                ),
                                                                                letterSpacing: 0.0,
                                                                                fontWeight: FlutterFlowTheme.of(context).bodySmall.fontWeight,
                                                                                fontStyle: FlutterFlowTheme.of(context).bodySmall.fontStyle,
                                                                              ),
                                                                        ),
                                                                        Text(
                                                                          dateTimeFormat(
                                                                            "d/M/y",
                                                                            searchItem.endDate!,
                                                                            locale:
                                                                                FFLocalizations.of(context).languageCode,
                                                                          ),
                                                                          style: FlutterFlowTheme.of(context)
                                                                              .bodySmall
                                                                              .override(
                                                                                font: GoogleFonts.inter(
                                                                                  fontWeight: FlutterFlowTheme.of(context).bodySmall.fontWeight,
                                                                                  fontStyle: FlutterFlowTheme.of(context).bodySmall.fontStyle,
                                                                                ),
                                                                                letterSpacing: 0.0,
                                                                                fontWeight: FlutterFlowTheme.of(context).bodySmall.fontWeight,
                                                                                fontStyle: FlutterFlowTheme.of(context).bodySmall.fontStyle,
                                                                              ),
                                                                        ),
                                                                      ],
                                                                    ),
                                                                  ].divide(const SizedBox(
                                                                      height:
                                                                          5.0)),
                                                                ),
                                                              ].divide(
                                                                  const SizedBox(
                                                                      height:
                                                                          5.0)),
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  );
                                                },
                                              ),
                                            );
                                          },
                                        );
                                      },
                                    ),
                                  ),
                                ),
                              if (!_model.searchActive)
                                Expanded(
                                  child: Container(
                                    decoration: const BoxDecoration(),
                                    child: Builder(
                                      builder: (context) {
                                        if (currentUserUid != '' ||
                                            isGuestUser) {
                                          return Builder(
                                            builder: (context) {
                                              if (_showsFullGameCatalog) {
                                                _logHomeUserContext(
                                                  branchName: 'adult_standard',
                                                  isMinor: false,
                                                );
                                                _runHomeBranchDiagnostics(
                                                  branchName: 'adult_standard',
                                                );
                                                return RefreshIndicator(
                                                  key: const Key(
                                                      'RefreshIndicator_967r95af'),
                                                  onRefresh:
                                                      _refreshHomeContent,
                                                  child: SingleChildScrollView(
                                                    physics:
                                                        const AlwaysScrollableScrollPhysics(),
                                                    child: Column(
                                                      mainAxisSize:
                                                          MainAxisSize.max,
                                                      children: [
                                                        _buildTopDynamicZone(
                                                            context),
                                                        _buildRecentWinnersZone(),
                                                        Container(
                                                          width:
                                                              double.infinity,
                                                          decoration:
                                                              const BoxDecoration(),
                                                          child: Column(
                                                            mainAxisSize:
                                                                MainAxisSize
                                                                    .max,
                                                            crossAxisAlignment:
                                                                CrossAxisAlignment
                                                                    .stretch,
                                                            children:
                                                                _sectionHeader(
                                                              context,
                                                              'JEUX \u00C0 LA UNE',
                                                              Builder(
                                                                builder:
                                                                    (context) {
                                                                  _logHomeQueryBranch(
                                                                    sectionName:
                                                                        'featured',
                                                                    branchName:
                                                                        'adult_standard',
                                                                    clauses: const [
                                                                      'hasWinner == false',
                                                                      'orderBy prize_value desc',
                                                                    ],
                                                                  );
                                                                  final featuredController =
                                                                      _model
                                                                          .setListViewController2(
                                                                    GamesRecord
                                                                        .collection
                                                                        .where(
                                                                          'hasWinner',
                                                                          isEqualTo:
                                                                              false,
                                                                        )
                                                                        .orderBy(
                                                                            'prize_value',
                                                                            descending:
                                                                                true),
                                                                  );
                                                                  return ListenableBuilder(
                                                                    listenable:
                                                                        featuredController,
                                                                    builder:
                                                                        (context,
                                                                            _) {
                                                                      final featuredGames = (featuredController.itemList ??
                                                                              const <GamesRecord>[])
                                                                          .where(
                                                                              _isGameVisibleForPlayer)
                                                                          .toList();

                                                                      if (featuredController
                                                                              .itemList !=
                                                                          null) {
                                                                        return Container(
                                                                          width:
                                                                              double.infinity,
                                                                          height:
                                                                              AppStyles.gameCardHeight + 8.0,
                                                                          decoration:
                                                                              const BoxDecoration(),
                                                                          child:
                                                                              _buildFeaturedGamesCarousel(
                                                                            context,
                                                                            featuredGames,
                                                                            'À la une',
                                                                          ),
                                                                        );
                                                                      }

                                                                      return FutureBuilder<
                                                                          Map<String,
                                                                              EnseignesRecord>>(
                                                                        future:
                                                                            _getFeaturedEnseignesForGames(
                                                                          featuredGames,
                                                                        ),
                                                                        builder:
                                                                            (context,
                                                                                enseignesSnapshot) {
                                                                          final enseignesByPath =
                                                                              enseignesSnapshot.data ?? const <String, EnseignesRecord>{};

                                                                          return Container(
                                                                            width:
                                                                                double.infinity,
                                                                            height:
                                                                                AppStyles.gameCardHeight + 8.0,
                                                                            decoration:
                                                                                const BoxDecoration(),
                                                                            child:
                                                                                PagedListView<DocumentSnapshot<Object?>?, GamesRecord>.separated(
                                                                              pagingController: featuredController,
                                                                              padding: EdgeInsets.zero,
                                                                              primary: false,
                                                                              reverse: false,
                                                                              scrollDirection: Axis.horizontal,
                                                                              separatorBuilder: (context, separatorIndex) {
                                                                                final items = featuredController.itemList ?? const <GamesRecord>[];
                                                                                final currentItemVisible = separatorIndex < items.length && _isGameVisibleForPlayer(items[separatorIndex]);
                                                                                final nextItemVisible = separatorIndex + 1 < items.length && _isGameVisibleForPlayer(items[separatorIndex + 1]);

                                                                                if (!currentItemVisible || !nextItemVisible) {
                                                                                  return const SizedBox.shrink();
                                                                                }

                                                                                return const SizedBox(width: _homeHorizontalCardGap);
                                                                              },
                                                                              builderDelegate: PagedChildBuilderDelegate<GamesRecord>(
                                                                                // Customize what your widget looks like when it's loading the first page.
                                                                                firstPageProgressIndicatorBuilder: (_) => _buildHomeCarouselLoading(),
                                                                                // Customize what your widget looks like when it's loading another page.
                                                                                newPageProgressIndicatorBuilder: (_) => _buildHomeCarouselLoading(
                                                                                  message: 'Chargement...',
                                                                                ),
                                                                                firstPageErrorIndicatorBuilder: (_) => _buildHomeCarouselError(
                                                                                  error: featuredController.error,
                                                                                  onRetry: featuredController.refresh,
                                                                                ),
                                                                                newPageErrorIndicatorBuilder: (_) => _buildHomeCarouselError(
                                                                                  error: featuredController.error,
                                                                                  onRetry: featuredController.refresh,
                                                                                ),
                                                                                noItemsFoundIndicatorBuilder: (_) => const SizedBox(
                                                                                  height: AppStyles.gameCardHeight,
                                                                                  child: ListEmptyComponentWidget(
                                                                                    title: 'Liste vide',
                                                                                    description: 'Il n\'y a pas de jeux pour le moment',
                                                                                  ),
                                                                                ),
                                                                                itemBuilder: (context, listViewGamesRecord, listViewIndex) {
                                                                                  if (!_isGameVisibleForPlayer(listViewGamesRecord)) {
                                                                                    return const SizedBox.shrink();
                                                                                  }
                                                                                  final enseigne = listViewGamesRecord.enseigneId != null ? enseignesByPath[listViewGamesRecord.enseigneId!.path] : null;
                                                                                  return _buildHomeGameCard(
                                                                                    game: listViewGamesRecord,
                                                                                    enseigne: enseigne,
                                                                                    prizeText: listViewGamesRecord.prizeValue == 0 ? 'Gains instantan\u00E9s' : _formatEuroAmount(listViewGamesRecord.prizeValue),
                                                                                    endDateText: listViewGamesRecord.endDate != null ? "Jusqu'au : ${dateTimeFormat('d/M/y', listViewGamesRecord.endDate, locale: FFLocalizations.of(context).languageCode)}" : "Jusqu'au : -",
                                                                                    onTap: () async {
                                                                                      await _openGameDetails(listViewGamesRecord);
                                                                                    },
                                                                                  );
                                                                                },
                                                                              ),
                                                                            ),
                                                                          );
                                                                        },
                                                                      );
                                                                    },
                                                                  );
                                                                },
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                        _buildAdHomeBannerZone(
                                                            context),
                                                        _buildReferralGamesZone(
                                                            context),
                                                        _buildActiveAnimationsSection(
                                                          context,
                                                          leadingGap:
                                                              _homeSpaceBeforeTitle,
                                                          titleGap:
                                                              _homeSpaceAfterTitle,
                                                        ),
                                                        Container(
                                                          width:
                                                              double.infinity,
                                                          decoration:
                                                              const BoxDecoration(),
                                                          child: Column(
                                                            mainAxisSize:
                                                                MainAxisSize
                                                                    .min,
                                                            crossAxisAlignment:
                                                                CrossAxisAlignment
                                                                    .stretch,
                                                            children: [
                                                              ..._sectionHeader(
                                                                context,
                                                                'NOUVEAUT\u00C9S',
                                                                Builder(
                                                                  builder:
                                                                      (context) {
                                                                    _logHomeQueryBranch(
                                                                      sectionName:
                                                                          'new',
                                                                      branchName:
                                                                          'adult_standard',
                                                                      clauses: const [
                                                                        'hasWinner == false',
                                                                        'orderBy created_time desc',
                                                                      ],
                                                                    );
                                                                    final newGamesController =
                                                                        _model
                                                                            .setListViewController3(
                                                                      GamesRecord
                                                                          .collection
                                                                          .where(
                                                                            'hasWinner',
                                                                            isEqualTo:
                                                                                false,
                                                                          )
                                                                          .orderBy(
                                                                              'created_time',
                                                                              descending: true),
                                                                    );
                                                                    return ListenableBuilder(
                                                                      listenable:
                                                                          newGamesController,
                                                                      builder:
                                                                          (context,
                                                                              _) {
                                                                        final newGames = (newGamesController.itemList ??
                                                                                const <GamesRecord>[])
                                                                            .where(_isGameVisibleForPlayer)
                                                                            .toList();
                                                                        _logHomeGamesSection(
                                                                          'nouveautés',
                                                                          newGamesController.itemList ??
                                                                              const <GamesRecord>[],
                                                                          newGames,
                                                                        );

                                                                        if (newGamesController.itemList !=
                                                                            null) {
                                                                          return FutureBuilder<
                                                                              Map<String, EnseignesRecord>>(
                                                                            future:
                                                                                _getNewGamesEnseignesForGames(
                                                                              newGames,
                                                                            ),
                                                                            builder:
                                                                                (context, enseignesSnapshot) {
                                                                              final enseignesByPath = enseignesSnapshot.data ?? const <String, EnseignesRecord>{};
                                                                              return Container(
                                                                                width: double.infinity,
                                                                                height: AppStyles.gameCardHeight + 8.0,
                                                                                decoration: const BoxDecoration(
                                                                                  color: Colors.transparent,
                                                                                ),
                                                                                child: ListView.separated(
                                                                                  padding: EdgeInsets.zero,
                                                                                  primary: false,
                                                                                  scrollDirection: Axis.horizontal,
                                                                                  itemCount: newGames.length,
                                                                                  separatorBuilder: (_, __) => const SizedBox(width: _homeHorizontalCardGap),
                                                                                  itemBuilder: (context, index) {
                                                                                    final game = newGames[index];
                                                                                    final enseigne = game.enseigneId != null ? enseignesByPath[game.enseigneId!.path] : null;
                                                                                    return _buildHomeGameCard(
                                                                                      game: game,
                                                                                      enseigne: enseigne,
                                                                                      prizeText: game.prizeValue == 0 ? 'Gains instantan\u00E9s' : _formatEuroAmount(game.prizeValue),
                                                                                      endDateText: game.endDate != null ? "Jusqu'au : ${dateTimeFormat('d/M/y', game.endDate, locale: FFLocalizations.of(context).languageCode)}" : "Jusqu'au : -",
                                                                                      onTap: () async {
                                                                                        await _openGameDetails(game);
                                                                                      },
                                                                                    );
                                                                                  },
                                                                                ),
                                                                              );
                                                                            },
                                                                          );
                                                                        }

                                                                        return FutureBuilder<
                                                                            Map<String,
                                                                                EnseignesRecord>>(
                                                                          future:
                                                                              _getNewGamesEnseignesForGames(
                                                                            newGames,
                                                                          ),
                                                                          builder:
                                                                              (context, enseignesSnapshot) {
                                                                            final enseignesByPath =
                                                                                enseignesSnapshot.data ?? const <String, EnseignesRecord>{};

                                                                            return Container(
                                                                              width: double.infinity,
                                                                              height: AppStyles.gameCardHeight + 8.0,
                                                                              decoration: const BoxDecoration(
                                                                                color: Colors.transparent,
                                                                              ),
                                                                              child: PagedListView<DocumentSnapshot<Object?>?, GamesRecord>.separated(
                                                                                pagingController: newGamesController,
                                                                                padding: EdgeInsets.zero,
                                                                                primary: false,
                                                                                reverse: false,
                                                                                scrollDirection: Axis.horizontal,
                                                                                separatorBuilder: (context, separatorIndex) {
                                                                                  final items = newGamesController.itemList ?? const <GamesRecord>[];
                                                                                  final currentItemVisible = separatorIndex < items.length && _isGameVisibleForPlayer(items[separatorIndex]);
                                                                                  final nextItemVisible = separatorIndex + 1 < items.length && _isGameVisibleForPlayer(items[separatorIndex + 1]);

                                                                                  if (!currentItemVisible || !nextItemVisible) {
                                                                                    return const SizedBox.shrink();
                                                                                  }

                                                                                  return const SizedBox(width: _homeHorizontalCardGap);
                                                                                },
                                                                                builderDelegate: PagedChildBuilderDelegate<GamesRecord>(
                                                                                  // Customize what your widget looks like when it's loading the first page.
                                                                                  firstPageProgressIndicatorBuilder: (_) => _buildHomeCarouselLoading(),
                                                                                  // Customize what your widget looks like when it's loading another page.
                                                                                  newPageProgressIndicatorBuilder: (_) => _buildHomeCarouselLoading(
                                                                                    message: 'Chargement...',
                                                                                  ),
                                                                                  firstPageErrorIndicatorBuilder: (_) => _buildHomeCarouselError(
                                                                                    error: newGamesController.error,
                                                                                    onRetry: newGamesController.refresh,
                                                                                  ),
                                                                                  newPageErrorIndicatorBuilder: (_) => _buildHomeCarouselError(
                                                                                    error: newGamesController.error,
                                                                                    onRetry: newGamesController.refresh,
                                                                                  ),
                                                                                  noItemsFoundIndicatorBuilder: (_) => const ListEmptyComponentWidget(
                                                                                    title: 'Aucune nouveaut\u00E9',
                                                                                    description: 'Votre liste est actuellement vide',
                                                                                  ),
                                                                                  itemBuilder: (context, listViewGamesRecord, listViewIndex) {
                                                                                    if (!_isGameVisibleForPlayer(listViewGamesRecord)) {
                                                                                      return const SizedBox.shrink();
                                                                                    }

                                                                                    final enseigne = listViewGamesRecord.enseigneId != null ? enseignesByPath[listViewGamesRecord.enseigneId!.path] : null;

                                                                                    return _buildHomeGameCard(
                                                                                      game: listViewGamesRecord,
                                                                                      enseigne: enseigne,
                                                                                      prizeText: listViewGamesRecord.prizeValue == 0 ? 'Gains instantan\u00E9s' : _formatEuroAmount(listViewGamesRecord.prizeValue),
                                                                                      endDateText: listViewGamesRecord.endDate != null ? "Jusqu'au : ${dateTimeFormat('d/M/y', listViewGamesRecord.endDate, locale: FFLocalizations.of(context).languageCode)}" : "Jusqu'au : -",
                                                                                      onTap: () async {
                                                                                        await _openGameDetails(listViewGamesRecord);
                                                                                      },
                                                                                    );
                                                                                  },
                                                                                ),
                                                                              ),
                                                                            );
                                                                          },
                                                                        );
                                                                      },
                                                                    );
                                                                  },
                                                                ),
                                                              ),
                                                              // Order (27/10/2026): Nouveautés, then Bientôt finis.
                                                              Container(
                                                                width: double
                                                                    .infinity,
                                                                decoration:
                                                                    const BoxDecoration(),
                                                                child: Column(
                                                                  mainAxisSize:
                                                                      MainAxisSize
                                                                          .max,
                                                                  crossAxisAlignment:
                                                                      CrossAxisAlignment
                                                                          .stretch,
                                                                  children:
                                                                      _sectionHeader(
                                                                    context,
                                                                    'BIENT\u00D4T FINIS',
                                                                    Builder(
                                                                      builder:
                                                                          (context) {
                                                                        _logHomeQueryBranch(
                                                                          sectionName:
                                                                              'endingSoon',
                                                                          branchName:
                                                                              'adult_standard',
                                                                          clauses: [
                                                                            'hasWinner == false',
                                                                            'end_date > ${_homeGamesQueryStart.toIso8601String()}',
                                                                            'orderBy end_date asc',
                                                                          ],
                                                                        );
                                                                        final endingSoonController =
                                                                            _model.setListViewController4(
                                                                          GamesRecord
                                                                              .collection
                                                                              .where(
                                                                                'hasWinner',
                                                                                isEqualTo: false,
                                                                              )
                                                                              .where(
                                                                                'end_date',
                                                                                isGreaterThan: _homeGamesQueryStart,
                                                                              )
                                                                              .orderBy('end_date'),
                                                                        );
                                                                        return ListenableBuilder(
                                                                          listenable:
                                                                              endingSoonController,
                                                                          builder:
                                                                              (context, _) {
                                                                            final endingSoonGames =
                                                                                (endingSoonController.itemList ?? const <GamesRecord>[]).where(_isGameVisibleForPlayer).toList();
                                                                            _logHomeGamesSection(
                                                                              'bientôt finis',
                                                                              endingSoonController.itemList ?? const <GamesRecord>[],
                                                                              endingSoonGames,
                                                                            );
                                                                            if (endingSoonController.itemList !=
                                                                                null) {
                                                                              return FutureBuilder<Map<String, EnseignesRecord>>(
                                                                                future: _getEndingSoonEnseignesForGames(
                                                                                  endingSoonGames,
                                                                                ),
                                                                                builder: (context, enseignesSnapshot) {
                                                                                  final enseignesByPath = enseignesSnapshot.data ?? const <String, EnseignesRecord>{};
                                                                                  if (endingSoonGames.isEmpty) {
                                                                                    return const SizedBox.shrink();
                                                                                  }
                                                                                  return Container(
                                                                                    width: double.infinity,
                                                                                    height: AppStyles.gameCardHeight + 8.0,
                                                                                    decoration: const BoxDecoration(
                                                                                      color: Colors.transparent,
                                                                                    ),
                                                                                    child: ListView.separated(
                                                                                      padding: EdgeInsets.zero,
                                                                                      primary: false,
                                                                                      scrollDirection: Axis.horizontal,
                                                                                      itemCount: endingSoonGames.length,
                                                                                      separatorBuilder: (_, __) => const SizedBox(width: _homeHorizontalCardGap),
                                                                                      itemBuilder: (context, index) {
                                                                                        final game = endingSoonGames[index];
                                                                                        final enseigne = game.enseigneId != null ? enseignesByPath[game.enseigneId!.path] : null;
                                                                                        return _buildHomeGameCard(
                                                                                          game: game,
                                                                                          enseigne: enseigne,
                                                                                          prizeText: game.prizeValue == 0 ? 'Gains instantan\u00E9s' : _formatEuroAmount(game.prizeValue),
                                                                                          endDateText: game.endDate != null ? "Jusqu'au : ${dateTimeFormat('d/M/y', game.endDate, locale: FFLocalizations.of(context).languageCode)}" : "Jusqu'au : -",
                                                                                          onTap: () async {
                                                                                            await _openGameDetails(game);
                                                                                          },
                                                                                        );
                                                                                      },
                                                                                    ),
                                                                                  );
                                                                                },
                                                                              );
                                                                            }
                                                                            return FutureBuilder<Map<String, EnseignesRecord>>(
                                                                              future: _getEndingSoonEnseignesForGames(
                                                                                endingSoonGames,
                                                                              ),
                                                                              builder: (context, enseignesSnapshot) {
                                                                                final enseignesByPath = enseignesSnapshot.data ?? const <String, EnseignesRecord>{};

                                                                                return Container(
                                                                                  width: double.infinity,
                                                                                  height: AppStyles.gameCardHeight + 8.0,
                                                                                  decoration: const BoxDecoration(
                                                                                    color: Colors.transparent,
                                                                                  ),
                                                                                  child: PagedListView<DocumentSnapshot<Object?>?, GamesRecord>.separated(
                                                                                    pagingController: endingSoonController,
                                                                                    padding: EdgeInsets.zero,
                                                                                    primary: false,
                                                                                    reverse: false,
                                                                                    scrollDirection: Axis.horizontal,
                                                                                    separatorBuilder: (_, __) => const SizedBox(width: 10.0),
                                                                                    builderDelegate: PagedChildBuilderDelegate<GamesRecord>(
                                                                                      // Customize what your widget looks like when it's loading the first page.
                                                                                      firstPageProgressIndicatorBuilder: (_) => _buildHomeCarouselLoading(),
                                                                                      // Customize what your widget looks like when it's loading another page.
                                                                                      newPageProgressIndicatorBuilder: (_) => _buildHomeCarouselLoading(
                                                                                        message: 'Chargement...',
                                                                                      ),
                                                                                      firstPageErrorIndicatorBuilder: (_) => _buildHomeCarouselError(
                                                                                        error: endingSoonController.error,
                                                                                        onRetry: endingSoonController.refresh,
                                                                                      ),
                                                                                      newPageErrorIndicatorBuilder: (_) => _buildHomeCarouselError(
                                                                                        error: endingSoonController.error,
                                                                                        onRetry: endingSoonController.refresh,
                                                                                      ),
                                                                                      noItemsFoundIndicatorBuilder: (_) => const ListEmptyComponentWidget(
                                                                                        title: 'Aucun jeux',
                                                                                        description: ' ',
                                                                                      ),
                                                                                      itemBuilder: (context, listViewGamesRecord, listViewIndex) {
                                                                                        final enseigne = listViewGamesRecord.enseigneId != null ? enseignesByPath[listViewGamesRecord.enseigneId!.path] : null;
                                                                                        return _buildHomeGameCard(
                                                                                          game: listViewGamesRecord,
                                                                                          enseigne: enseigne,
                                                                                          prizeText: listViewGamesRecord.prizeValue == 0 ? 'Gains instantan\u00E9s' : _formatEuroAmount(listViewGamesRecord.prizeValue),
                                                                                          endDateText: listViewGamesRecord.endDate != null ? "Jusqu'au : ${dateTimeFormat('d/M/y', listViewGamesRecord.endDate, locale: FFLocalizations.of(context).languageCode)}" : "Jusqu'au : -",
                                                                                          onTap: () async {
                                                                                            await _openGameDetails(listViewGamesRecord);
                                                                                          },
                                                                                        );
                                                                                      },
                                                                                    ),
                                                                                  ),
                                                                                );
                                                                              },
                                                                            );
                                                                          },
                                                                        );
                                                                      },
                                                                    ),
                                                                  ),
                                                                ),
                                                              ),
                                                              KeyedSubtree(
                                                                key:
                                                                    _bonusFideliteSectionKey,
                                                                child:
                                                                    _buildBonusGamesZone(),
                                                              ),
                                                              ..._sectionHeader(
                                                                context,
                                                                'JEUX TERMIN\u00C9S',
                                                                StreamBuilder<
                                                                    List<
                                                                        GamesRecord>>(
                                                                  stream:
                                                                      _recentlyEndedGamesStream,
                                                                  builder: (context,
                                                                      snapshot) {
                                                                    if (snapshot
                                                                        .hasError) {
                                                                      return _buildHomeCarouselError(
                                                                        error: snapshot
                                                                            .error,
                                                                        onRetry:
                                                                            () =>
                                                                                safeSetState(() {}),
                                                                      );
                                                                    }
                                                                    if (!snapshot
                                                                        .hasData) {
                                                                      return _buildHomeCarouselLoading();
                                                                    }
                                                                    _markHomeDataReady(
                                                                      itemCount:
                                                                          snapshot.data?.length ??
                                                                              0,
                                                                    );
                                                                    final now =
                                                                        getCurrentTimestamp;
                                                                    final recentlyEndedGames = snapshot
                                                                        .data!
                                                                        .where((g) =>
                                                                            isRecentlyEndedGameVisibleForPlayer(
                                                                              data: g.snapshotData,
                                                                              endDate: g.endDate,
                                                                              now: now,
                                                                            ))
                                                                        .toList();

                                                                    return StreamBuilder<
                                                                        QuerySnapshot<
                                                                            Map<String,
                                                                                dynamic>>>(
                                                                      stream:
                                                                          _finishedAnimationsStream,
                                                                      builder:
                                                                          (context,
                                                                              animationsSnapshot) {
                                                                        if (animationsSnapshot
                                                                            .hasError) {
                                                                          return _buildHomeCarouselError(
                                                                            error:
                                                                                animationsSnapshot.error,
                                                                            onRetry: () =>
                                                                                safeSetState(() {}),
                                                                          );
                                                                        }
                                                                        if (!animationsSnapshot
                                                                            .hasData) {
                                                                          return _buildHomeCarouselLoading(
                                                                            message:
                                                                                'Chargement...',
                                                                          );
                                                                        }

                                                                        final thirtyDaysAgo =
                                                                            now.subtract(
                                                                          const Duration(
                                                                              days: 30),
                                                                        );
                                                                        final recentEndedAnimations = animationsSnapshot
                                                                            .data!
                                                                            .docs
                                                                            .where((doc) {
                                                                          final data =
                                                                              doc.data();
                                                                          final endDate =
                                                                              _readAnimationDate(
                                                                            data,
                                                                            'end_date',
                                                                          );
                                                                          if (endDate ==
                                                                              null) {
                                                                            return false;
                                                                          }
                                                                          return !endDate.isAfter(now) &&
                                                                              endDate.isAfter(thirtyDaysAgo);
                                                                        }).toList();

                                                                        final finishedItems = <Map<
                                                                            String,
                                                                            dynamic>>[
                                                                          ...recentlyEndedGames
                                                                              .map(
                                                                            (game) =>
                                                                                {
                                                                              'type': 'game',
                                                                              'endDate': game.endDate,
                                                                              'game': game,
                                                                            },
                                                                          ),
                                                                          ...recentEndedAnimations
                                                                              .map(
                                                                            (animation) =>
                                                                                {
                                                                              'type': 'animation',
                                                                              'endDate': _readAnimationDate(
                                                                                animation.data(),
                                                                                'end_date',
                                                                              ),
                                                                              'animation': animation,
                                                                            },
                                                                          ),
                                                                        ]..sort((a,
                                                                              b) {
                                                                            final aDate =
                                                                                a['endDate'] as DateTime? ?? DateTime.fromMillisecondsSinceEpoch(0);
                                                                            final bDate =
                                                                                b['endDate'] as DateTime? ?? DateTime.fromMillisecondsSinceEpoch(0);
                                                                            return bDate.compareTo(aDate);
                                                                          });

                                                                        if (finishedItems
                                                                            .isEmpty) {
                                                                          return const SizedBox(
                                                                            height:
                                                                                AppStyles.finishedGameListHeight,
                                                                            child:
                                                                                ListEmptyComponentWidget(
                                                                              title: 'Aucun jeu termin\u00E9',
                                                                              description: ' ',
                                                                            ),
                                                                          );
                                                                        }

                                                                        return SizedBox(
                                                                          width:
                                                                              double.infinity,
                                                                          height:
                                                                              AppStyles.finishedGameListHeight,
                                                                          child:
                                                                              ListView.separated(
                                                                            padding:
                                                                                EdgeInsets.zero,
                                                                            primary:
                                                                                false,
                                                                            scrollDirection:
                                                                                Axis.horizontal,
                                                                            itemCount:
                                                                                finishedItems.length,
                                                                            separatorBuilder: (_, __) =>
                                                                                const SizedBox(width: 10.0),
                                                                            itemBuilder:
                                                                                (context, idx) {
                                                                              final item = finishedItems[idx];
                                                                              if (item['type'] == 'game') {
                                                                                final game = item['game'] as GamesRecord;
                                                                                return FutureBuilder<EnseignesRecord>(
                                                                                  future: _getCachedEnseigneFuture(game.enseigneId!),
                                                                                  builder: (context, enseigneSnapshot) {
                                                                                    final enseigne = enseigneSnapshot.data;
                                                                                    // "Lots attribués" only once an attribution is confirmed on the game.
                                                                                    final finishedBadgeText = finishedGameStatusText(game.snapshotData);
                                                                                    final finishedInfoText = finishedBadgeText;
                                                                                    final finishedEndDateText = gameCardEndDateText(
                                                                                      endDate: game.endDate,
                                                                                      finished: true,
                                                                                      format: (d) => dateTimeFormat('d/M/y', d, locale: FFLocalizations.of(context).languageCode),
                                                                                    );
                                                                                    if (game.mainPrizeWinner == null) {
                                                                                      return _buildHomeGameCard(
                                                                                        game: game,
                                                                                        enseigne: enseigne,
                                                                                        prizeText: game.prizeValue == 0 ? 'Gains instantan\u00E9s' : _formatEuroAmount(game.prizeValue),
                                                                                        endDateText: finishedEndDateText,
                                                                                        badgeText: finishedBadgeText,
                                                                                        isFinished: true,
                                                                                        fitContent: true,
                                                                                        finishedInfoText: finishedInfoText,
                                                                                        imageHeight: AppStyles.finishedGameImageHeight,
                                                                                        onTap: () async {
                                                                                          await _openGameDetails(game);
                                                                                        },
                                                                                      );
                                                                                    }
                                                                                    return FutureBuilder<UsersRecord?>(
                                                                                      future: fetchWinnerUserIfNeeded(
                                                                                        gameData: game.snapshotData,
                                                                                        winnerRef: game.mainPrizeWinner,
                                                                                      ),
                                                                                      builder: (context, winnerSnapshot) {
                                                                                        final winner = winnerSnapshot.data;
                                                                                        final winnerLabel = buildWinnerLabelFromSources(
                                                                                          gameData: game.snapshotData,
                                                                                          user: winner,
                                                                                          fallback: 'Gagnant annonc\u00E9',
                                                                                        );
                                                                                        return _buildHomeGameCard(
                                                                                          game: game,
                                                                                          enseigne: enseigne,
                                                                                          prizeText: game.prizeValue == 0 ? 'Gains instantan\u00E9s' : _formatEuroAmount(game.prizeValue),
                                                                                          endDateText: finishedEndDateText,
                                                                                          badgeText: finishedBadgeText,
                                                                                          winnerText: winnerLabel,
                                                                                          winnerMaxLines: 1,
                                                                                          isFinished: true,
                                                                                          fitContent: true,
                                                                                          finishedInfoText: finishedInfoText,
                                                                                          imageHeight: AppStyles.finishedGameImageHeight,
                                                                                          onTap: () async {
                                                                                            await _openGameDetails(game);
                                                                                          },
                                                                                        );
                                                                                      },
                                                                                    );
                                                                                  },
                                                                                );
                                                                              }

                                                                              final animation = item['animation'] as QueryDocumentSnapshot<Map<String, dynamic>>;
                                                                              final animationData = animation.data();
                                                                              return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                                                                                stream: _publicWinnerStream(animation.id),
                                                                                builder: (context, winnerSnapshot) {
                                                                                  final winnerData = winnerSnapshot.data?.data() ?? const <String, dynamic>{};
                                                                                  final winnerLabel = (winnerData['label'] as String? ?? '').trim();
                                                                                  return _buildFinishedAnimationHomeCard(
                                                                                    context,
                                                                                    animationId: animation.id,
                                                                                    name: _readAnimationText(animationData, 'name').isNotEmpty ? _readAnimationText(animationData, 'name') : 'Animation',
                                                                                    coverImage: _readAnimationText(animationData, 'cover_image'),
                                                                                    endDate: _readAnimationDate(animationData, 'end_date'),
                                                                                    winnerText: winnerLabel,
                                                                                  );
                                                                                },
                                                                              );
                                                                            },
                                                                          ),
                                                                        );
                                                                      },
                                                                    );
                                                                  },
                                                                ),
                                                              ),
                                                              _buildDrawnReferralGameZone(
                                                                  context),
                                                              _buildMerchantReferralZone(
                                                                  context),
                                                              _buildAdHomeReferralBannerZone(
                                                                  context),
                                                            ],
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                );
                                              } else {
                                                _logHomeUserContext(
                                                  branchName: 'minor_filtered',
                                                  isMinor: true,
                                                );
                                                _runHomeBranchDiagnostics(
                                                  branchName: 'minor_filtered',
                                                );
                                                return SingleChildScrollView(
                                                  child: Column(
                                                    mainAxisSize:
                                                        MainAxisSize.max,
                                                    children: [
                                                      _buildActiveAnimationsSection(
                                                        context,
                                                        restrictToAdultSafe:
                                                            true,
                                                      ),
                                                      Container(
                                                        width: double.infinity,
                                                        decoration:
                                                            const BoxDecoration(),
                                                        child: Column(
                                                          mainAxisSize:
                                                              MainAxisSize.max,
                                                          crossAxisAlignment:
                                                              CrossAxisAlignment
                                                                  .stretch,
                                                          children: [
                                                            Padding(
                                                              padding:
                                                                  const EdgeInsetsDirectional
                                                                      .fromSTEB(
                                                                      _homeSectionTitleLeftInset,
                                                                      0.0,
                                                                      0.0,
                                                                      16.0),
                                                              child: Text(
                                                                'JEUX \u00C0 LA UNE',
                                                                style: FlutterFlowTheme.of(
                                                                        context)
                                                                    .titleLarge
                                                                    .override(
                                                                      font: GoogleFonts
                                                                          .interTight(
                                                                        fontWeight: FlutterFlowTheme.of(context)
                                                                            .titleLarge
                                                                            .fontWeight,
                                                                        fontStyle: FlutterFlowTheme.of(context)
                                                                            .titleLarge
                                                                            .fontStyle,
                                                                      ),
                                                                      fontSize:
                                                                          20.0,
                                                                      letterSpacing:
                                                                          0.0,
                                                                      fontWeight: FlutterFlowTheme.of(
                                                                              context)
                                                                          .titleLarge
                                                                          .fontWeight,
                                                                      fontStyle: FlutterFlowTheme.of(
                                                                              context)
                                                                          .titleLarge
                                                                          .fontStyle,
                                                                    ),
                                                              ),
                                                            ),
                                                            Container(
                                                              width: double
                                                                  .infinity,
                                                              height: AppStyles
                                                                  .gameCardHeight,
                                                              decoration:
                                                                  const BoxDecoration(),
                                                              child: PagedListView<
                                                                  DocumentSnapshot<
                                                                      Object?>?,
                                                                  GamesRecord>.separated(
                                                                // Branch réelle mineur: Firestore exclut les jeux
                                                                // `prohibited_for_minors != false` et les champs absents.
                                                                pagingController:
                                                                    _model
                                                                        .setListViewController5(
                                                                  GamesRecord
                                                                      .collection
                                                                      .where(
                                                                        'hasWinner',
                                                                        isEqualTo:
                                                                            false,
                                                                      )
                                                                      .where(
                                                                        'prohibited_for_minors',
                                                                        isEqualTo:
                                                                            false,
                                                                      )
                                                                      .orderBy(
                                                                          'prize_value',
                                                                          descending:
                                                                              true),
                                                                ),
                                                                padding:
                                                                    EdgeInsets
                                                                        .zero,
                                                                primary: false,
                                                                reverse: false,
                                                                scrollDirection:
                                                                    Axis.horizontal,
                                                                separatorBuilder:
                                                                    (context,
                                                                        separatorIndex) {
                                                                  final items = _model
                                                                          .listViewPagingController5
                                                                          ?.itemList ??
                                                                      const <GamesRecord>[];
                                                                  final currentItemVisible = separatorIndex <
                                                                          items
                                                                              .length &&
                                                                      _isGameVisibleForPlayer(
                                                                          items[
                                                                              separatorIndex]);
                                                                  final nextItemVisible = separatorIndex +
                                                                              1 <
                                                                          items
                                                                              .length &&
                                                                      _isGameVisibleForPlayer(items[
                                                                          separatorIndex +
                                                                              1]);

                                                                  if (!currentItemVisible ||
                                                                      !nextItemVisible) {
                                                                    return const SizedBox
                                                                        .shrink();
                                                                  }

                                                                  return const SizedBox(
                                                                      width:
                                                                          _homeHorizontalCardGap);
                                                                },
                                                                builderDelegate:
                                                                    PagedChildBuilderDelegate<
                                                                        GamesRecord>(
                                                                  // Customize what your widget looks like when it's loading the first page.
                                                                  firstPageProgressIndicatorBuilder:
                                                                      (_) =>
                                                                          _buildHomeCarouselLoading(),
                                                                  // Customize what your widget looks like when it's loading another page.
                                                                  newPageProgressIndicatorBuilder:
                                                                      (_) =>
                                                                          _buildHomeCarouselLoading(
                                                                    message:
                                                                        'Chargement...',
                                                                  ),
                                                                  firstPageErrorIndicatorBuilder:
                                                                      (_) =>
                                                                          _buildHomeCarouselError(
                                                                    error: _model
                                                                        .listViewPagingController5
                                                                        ?.error,
                                                                    onRetry: () => _model
                                                                        .listViewPagingController5
                                                                        ?.refresh(),
                                                                  ),
                                                                  newPageErrorIndicatorBuilder:
                                                                      (_) =>
                                                                          _buildHomeCarouselError(
                                                                    error: _model
                                                                        .listViewPagingController5
                                                                        ?.error,
                                                                    onRetry: () => _model
                                                                        .listViewPagingController5
                                                                        ?.refresh(),
                                                                  ),
                                                                  noItemsFoundIndicatorBuilder:
                                                                      (_) =>
                                                                          const SizedBox(
                                                                    height: AppStyles
                                                                        .gameCardHeight,
                                                                    child:
                                                                        ListEmptyComponentWidget(
                                                                      title:
                                                                          'Liste vide',
                                                                      description:
                                                                          'Il n\'y a pas de jeux pour le moment',
                                                                    ),
                                                                  ),
                                                                  itemBuilder:
                                                                      (context,
                                                                          _,
                                                                          listViewIndex) {
                                                                    final listViewGamesRecord = _model
                                                                        .listViewPagingController5!
                                                                        .itemList![listViewIndex];
                                                                    if (!_isGameVisibleForPlayer(
                                                                        listViewGamesRecord)) {
                                                                      return const SizedBox
                                                                          .shrink();
                                                                    }
                                                                    return FutureBuilder<
                                                                        EnseignesRecord>(
                                                                      future: _getCachedEnseigneFuture(
                                                                          listViewGamesRecord
                                                                              .enseigneId!),
                                                                      builder:
                                                                          (context,
                                                                              enseigneSnapshot) {
                                                                        final enseigne =
                                                                            enseigneSnapshot.data;
                                                                        return _buildHomeGameCard(
                                                                          game:
                                                                              listViewGamesRecord,
                                                                          enseigne:
                                                                              enseigne,
                                                                          prizeText: listViewGamesRecord.prizeValue == 0
                                                                              ? 'Gains instantan\u00E9s'
                                                                              : _formatEuroAmount(listViewGamesRecord.prizeValue),
                                                                          endDateText: listViewGamesRecord.endDate != null
                                                                              ? "Jusqu'au : ${dateTimeFormat('d/M/y', listViewGamesRecord.endDate, locale: FFLocalizations.of(context).languageCode)}"
                                                                              : "Jusqu'au : -",
                                                                          onTap:
                                                                              () async {
                                                                            await _openGameDetails(listViewGamesRecord);
                                                                          },
                                                                        );
                                                                      },
                                                                    );
                                                                  },
                                                                ),
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                      _buildAdHomeBannerZone(
                                                          context),
                                                      Container(
                                                        width: double.infinity,
                                                        decoration:
                                                            const BoxDecoration(),
                                                        child: Column(
                                                          mainAxisSize:
                                                              MainAxisSize.max,
                                                          crossAxisAlignment:
                                                              CrossAxisAlignment
                                                                  .stretch,
                                                          children: [
                                                            Padding(
                                                              padding:
                                                                  const EdgeInsetsDirectional
                                                                      .fromSTEB(
                                                                      _homeSectionTitleLeftInset,
                                                                      0.0,
                                                                      0.0,
                                                                      16.0),
                                                              child: Text(
                                                                'NOUVEAUT\u00C9S',
                                                                style: FlutterFlowTheme.of(
                                                                        context)
                                                                    .titleLarge
                                                                    .override(
                                                                      font: GoogleFonts
                                                                          .interTight(
                                                                        fontWeight: FlutterFlowTheme.of(context)
                                                                            .titleLarge
                                                                            .fontWeight,
                                                                        fontStyle: FlutterFlowTheme.of(context)
                                                                            .titleLarge
                                                                            .fontStyle,
                                                                      ),
                                                                      letterSpacing:
                                                                          0.0,
                                                                      fontWeight: FlutterFlowTheme.of(
                                                                              context)
                                                                          .titleLarge
                                                                          .fontWeight,
                                                                      fontStyle: FlutterFlowTheme.of(
                                                                              context)
                                                                          .titleLarge
                                                                          .fontStyle,
                                                                    ),
                                                              ),
                                                            ),
                                                            Container(
                                                              width: double
                                                                  .infinity,
                                                              height: AppStyles
                                                                  .gameCardHeight,
                                                              decoration:
                                                                  const BoxDecoration(
                                                                color: Colors
                                                                    .transparent,
                                                              ),
                                                              child: Builder(
                                                                builder:
                                                                    (context) {
                                                                  _logHomeQueryBranch(
                                                                    sectionName:
                                                                        'new',
                                                                    branchName:
                                                                        'minor_filtered',
                                                                    clauses: const [
                                                                      'hasWinner == false',
                                                                      'prohibited_for_minors == false',
                                                                      'orderBy created_time desc',
                                                                    ],
                                                                  );
                                                                  final newController =
                                                                      _model
                                                                          .setListViewController6(
                                                                    GamesRecord
                                                                        .collection
                                                                        .where(
                                                                          'hasWinner',
                                                                          isEqualTo:
                                                                              false,
                                                                        )
                                                                        .where(
                                                                          'prohibited_for_minors',
                                                                          isEqualTo:
                                                                              false,
                                                                        )
                                                                        .orderBy(
                                                                            'created_time',
                                                                            descending:
                                                                                true),
                                                                  );
                                                                  final visibleGames = (newController
                                                                              .itemList ??
                                                                          const <GamesRecord>[])
                                                                      .where(
                                                                          _isGameVisibleForPlayer)
                                                                      .toList();
                                                                  _logHomeGamesSection(
                                                                    'nouveautés',
                                                                    newController
                                                                            .itemList ??
                                                                        const <GamesRecord>[],
                                                                    visibleGames,
                                                                  );

                                                                  if (newController
                                                                          .itemList !=
                                                                      null) {
                                                                    return _buildHomeGamesCarousel(
                                                                      context,
                                                                      visibleGames,
                                                                      sectionName:
                                                                          'Nouveautés',
                                                                      emptyTitle:
                                                                          'Aucune nouveaut\u00E9',
                                                                      emptyDescription:
                                                                          'Votre liste est actuellement vide',
                                                                    );
                                                                  }

                                                                  return const SizedBox
                                                                      .shrink();
                                                                },
                                                              ),
                                                            ),
                                                            if (_model
                                                                    .listViewPagingController6
                                                                    ?.itemList ==
                                                                null)
                                                              Container(
                                                                width: double
                                                                    .infinity,
                                                                height: AppStyles
                                                                        .gameCardHeight +
                                                                    8.0,
                                                                decoration:
                                                                    const BoxDecoration(
                                                                  color: Colors
                                                                      .transparent,
                                                                ),
                                                                child: PagedListView<
                                                                    DocumentSnapshot<
                                                                        Object?>?,
                                                                    GamesRecord>.separated(
                                                                  pagingController:
                                                                      _model
                                                                          .setListViewController6(
                                                                    GamesRecord
                                                                        .collection
                                                                        .where(
                                                                          'hasWinner',
                                                                          isEqualTo:
                                                                              false,
                                                                        )
                                                                        .where(
                                                                          'prohibited_for_minors',
                                                                          isEqualTo:
                                                                              false,
                                                                        )
                                                                        .orderBy(
                                                                            'created_time',
                                                                            descending:
                                                                                true),
                                                                  ),
                                                                  padding:
                                                                      EdgeInsets
                                                                          .zero,
                                                                  primary:
                                                                      false,
                                                                  reverse:
                                                                      false,
                                                                  scrollDirection:
                                                                      Axis.horizontal,
                                                                  separatorBuilder:
                                                                      (context,
                                                                          separatorIndex) {
                                                                    final items = _model
                                                                            .listViewPagingController6
                                                                            ?.itemList ??
                                                                        const <GamesRecord>[];
                                                                    final currentItemVisible = separatorIndex <
                                                                            items
                                                                                .length &&
                                                                        _isGameVisibleForPlayer(
                                                                            items[separatorIndex]);
                                                                    final nextItemVisible = separatorIndex +
                                                                                1 <
                                                                            items
                                                                                .length &&
                                                                        _isGameVisibleForPlayer(items[separatorIndex +
                                                                            1]);

                                                                    if (!currentItemVisible ||
                                                                        !nextItemVisible) {
                                                                      return const SizedBox
                                                                          .shrink();
                                                                    }

                                                                    return const SizedBox(
                                                                        width:
                                                                            _homeHorizontalCardGap);
                                                                  },
                                                                  builderDelegate:
                                                                      PagedChildBuilderDelegate<
                                                                          GamesRecord>(
                                                                    // Customize what your widget looks like when it's loading the first page.
                                                                    firstPageProgressIndicatorBuilder:
                                                                        (_) =>
                                                                            _buildHomeCarouselLoading(),
                                                                    // Customize what your widget looks like when it's loading another page.
                                                                    newPageProgressIndicatorBuilder:
                                                                        (_) =>
                                                                            _buildHomeCarouselLoading(
                                                                      message:
                                                                          'Chargement...',
                                                                    ),
                                                                    firstPageErrorIndicatorBuilder:
                                                                        (_) =>
                                                                            _buildHomeCarouselError(
                                                                      error: _model
                                                                          .listViewPagingController6
                                                                          ?.error,
                                                                      onRetry: () => _model
                                                                          .listViewPagingController6
                                                                          ?.refresh(),
                                                                    ),
                                                                    newPageErrorIndicatorBuilder:
                                                                        (_) =>
                                                                            _buildHomeCarouselError(
                                                                      error: _model
                                                                          .listViewPagingController6
                                                                          ?.error,
                                                                      onRetry: () => _model
                                                                          .listViewPagingController6
                                                                          ?.refresh(),
                                                                    ),
                                                                    noItemsFoundIndicatorBuilder:
                                                                        (_) =>
                                                                            const ListEmptyComponentWidget(
                                                                      title:
                                                                          'Aucune nouveaut\u00E9',
                                                                      description:
                                                                          'Votre liste est actuellement vide',
                                                                    ),
                                                                    itemBuilder:
                                                                        (context,
                                                                            _,
                                                                            listViewIndex) {
                                                                      final listViewGamesRecord = _model
                                                                          .listViewPagingController6!
                                                                          .itemList![listViewIndex];
                                                                      if (!_isGameVisibleForPlayer(
                                                                          listViewGamesRecord)) {
                                                                        return const SizedBox
                                                                            .shrink();
                                                                      }
                                                                      return FutureBuilder<
                                                                          EnseignesRecord>(
                                                                        future:
                                                                            _getCachedEnseigneFuture(listViewGamesRecord.enseigneId!),
                                                                        builder:
                                                                            (context,
                                                                                enseigneSnapshot) {
                                                                          final enseigne =
                                                                              enseigneSnapshot.data;
                                                                          return _buildHomeGameCard(
                                                                            game:
                                                                                listViewGamesRecord,
                                                                            enseigne:
                                                                                enseigne,
                                                                            prizeText: listViewGamesRecord.prizeValue == 0
                                                                                ? 'Gains instantan\u00E9s'
                                                                                : _formatEuroAmount(listViewGamesRecord.prizeValue),
                                                                            endDateText: listViewGamesRecord.endDate != null
                                                                                ? "Jusqu'au : ${dateTimeFormat('d/M/y', listViewGamesRecord.endDate, locale: FFLocalizations.of(context).languageCode)}"
                                                                                : "Jusqu'au : -",
                                                                            onTap:
                                                                                () async {
                                                                              await _openGameDetails(listViewGamesRecord);
                                                                            },
                                                                          );
                                                                        },
                                                                      );
                                                                    },
                                                                  ),
                                                                ),
                                                              ),
                                                          ],
                                                        ),
                                                      ),
                                                      Container(
                                                        decoration:
                                                            const BoxDecoration(),
                                                        child: Builder(
                                                          builder: (context) {
                                                            _logHomeQueryBranch(
                                                              sectionName:
                                                                  'endingSoon',
                                                              branchName:
                                                                  'minor_filtered',
                                                              clauses: [
                                                                'hasWinner == false',
                                                                'prohibited_for_minors == false',
                                                                'end_date > ${_homeGamesQueryStart.toIso8601String()}',
                                                                'orderBy end_date asc',
                                                              ],
                                                            );
                                                            final endingController =
                                                                _model
                                                                    .setListViewController7(
                                                              GamesRecord
                                                                  .collection
                                                                  .where(
                                                                    'hasWinner',
                                                                    isEqualTo:
                                                                        false,
                                                                  )
                                                                  .where(
                                                                    'prohibited_for_minors',
                                                                    isEqualTo:
                                                                        false,
                                                                  )
                                                                  .where(
                                                                    'end_date',
                                                                    isGreaterThan:
                                                                        _homeGamesQueryStart,
                                                                  )
                                                                  .orderBy(
                                                                      'end_date'),
                                                            );
                                                            final visibleGames =
                                                                (endingController
                                                                            .itemList ??
                                                                        const <GamesRecord>[])
                                                                    .where(
                                                                        _isGameVisibleForPlayer)
                                                                    .toList();

                                                            if (endingController
                                                                    .itemList !=
                                                                null) {
                                                              return Column(
                                                                mainAxisSize:
                                                                    MainAxisSize
                                                                        .max,
                                                                crossAxisAlignment:
                                                                    CrossAxisAlignment
                                                                        .stretch,
                                                                children: [
                                                                  Text(
                                                                    'BIENT\u00D4T FINIS',
                                                                    style: FlutterFlowTheme.of(
                                                                            context)
                                                                        .titleLarge
                                                                        .override(
                                                                          font:
                                                                              GoogleFonts.interTight(
                                                                            fontWeight:
                                                                                FlutterFlowTheme.of(context).titleLarge.fontWeight,
                                                                            fontStyle:
                                                                                FlutterFlowTheme.of(context).titleLarge.fontStyle,
                                                                          ),
                                                                          letterSpacing:
                                                                              0.0,
                                                                          fontWeight: FlutterFlowTheme.of(context)
                                                                              .titleLarge
                                                                              .fontWeight,
                                                                          fontStyle: FlutterFlowTheme.of(context)
                                                                              .titleLarge
                                                                              .fontStyle,
                                                                        ),
                                                                  ),
                                                                  Container(
                                                                    width: double
                                                                        .infinity,
                                                                    height: AppStyles
                                                                        .gameCardHeight,
                                                                    decoration:
                                                                        const BoxDecoration(
                                                                      color: Colors
                                                                          .transparent,
                                                                    ),
                                                                    child:
                                                                        _buildHomeGamesCarousel(
                                                                      context,
                                                                      visibleGames,
                                                                      sectionName:
                                                                          'Bientôt finis',
                                                                      emptyTitle:
                                                                          'Aucun jeux',
                                                                      emptyDescription:
                                                                          ' ',
                                                                    ),
                                                                  ),
                                                                ].divide(
                                                                    const SizedBox(
                                                                        height:
                                                                            5.0)),
                                                              );
                                                            }

                                                            return const SizedBox
                                                                .shrink();
                                                          },
                                                        ),
                                                      ),
                                                      if (_model
                                                              .listViewPagingController7
                                                              ?.itemList ==
                                                          null)
                                                        Container(
                                                          decoration:
                                                              const BoxDecoration(),
                                                          child: Column(
                                                            mainAxisSize:
                                                                MainAxisSize
                                                                    .max,
                                                            crossAxisAlignment:
                                                                CrossAxisAlignment
                                                                    .stretch,
                                                            children: [
                                                              Padding(
                                                                padding:
                                                                    const EdgeInsetsDirectional
                                                                        .fromSTEB(
                                                                        0.0,
                                                                        0.0,
                                                                        0.0,
                                                                        16.0),
                                                                child: Text(
                                                                  'BIENT\u00D4T FINIS',
                                                                  style: FlutterFlowTheme.of(
                                                                          context)
                                                                      .titleLarge
                                                                      .override(
                                                                        font: GoogleFonts
                                                                            .interTight(
                                                                          fontWeight: FlutterFlowTheme.of(context)
                                                                              .titleLarge
                                                                              .fontWeight,
                                                                          fontStyle: FlutterFlowTheme.of(context)
                                                                              .titleLarge
                                                                              .fontStyle,
                                                                        ),
                                                                        letterSpacing:
                                                                            0.0,
                                                                        fontWeight: FlutterFlowTheme.of(context)
                                                                            .titleLarge
                                                                            .fontWeight,
                                                                        fontStyle: FlutterFlowTheme.of(context)
                                                                            .titleLarge
                                                                            .fontStyle,
                                                                      ),
                                                                ),
                                                              ),
                                                              Container(
                                                                width: double
                                                                    .infinity,
                                                                height: AppStyles
                                                                        .gameCardHeight +
                                                                    8.0,
                                                                decoration:
                                                                    const BoxDecoration(
                                                                  color: Colors
                                                                      .transparent,
                                                                ),
                                                                child: PagedListView<
                                                                    DocumentSnapshot<
                                                                        Object?>?,
                                                                    GamesRecord>.separated(
                                                                  pagingController:
                                                                      _model
                                                                          .setListViewController7(
                                                                    GamesRecord
                                                                        .collection
                                                                        .where(
                                                                          'hasWinner',
                                                                          isEqualTo:
                                                                              false,
                                                                        )
                                                                        .where(
                                                                          'prohibited_for_minors',
                                                                          isEqualTo:
                                                                              false,
                                                                        )
                                                                        .where(
                                                                          'end_date',
                                                                          isGreaterThan:
                                                                              _homeGamesQueryStart,
                                                                        )
                                                                        .orderBy(
                                                                            'end_date'),
                                                                  ),
                                                                  padding:
                                                                      EdgeInsets
                                                                          .zero,
                                                                  primary:
                                                                      false,
                                                                  reverse:
                                                                      false,
                                                                  scrollDirection:
                                                                      Axis.horizontal,
                                                                  separatorBuilder:
                                                                      (context,
                                                                          separatorIndex) {
                                                                    final items = _model
                                                                            .listViewPagingController7
                                                                            ?.itemList ??
                                                                        const <GamesRecord>[];
                                                                    final currentItemVisible = separatorIndex <
                                                                            items
                                                                                .length &&
                                                                        _isGameVisibleForPlayer(
                                                                            items[separatorIndex]);
                                                                    final nextItemVisible = separatorIndex +
                                                                                1 <
                                                                            items
                                                                                .length &&
                                                                        _isGameVisibleForPlayer(items[separatorIndex +
                                                                            1]);

                                                                    if (!currentItemVisible ||
                                                                        !nextItemVisible) {
                                                                      return const SizedBox
                                                                          .shrink();
                                                                    }

                                                                    return const SizedBox(
                                                                        width:
                                                                            _homeHorizontalCardGap);
                                                                  },
                                                                  builderDelegate:
                                                                      PagedChildBuilderDelegate<
                                                                          GamesRecord>(
                                                                    // Customize what your widget looks like when it's loading the first page.
                                                                    firstPageProgressIndicatorBuilder:
                                                                        (_) =>
                                                                            _buildHomeCarouselLoading(),
                                                                    // Customize what your widget looks like when it's loading another page.
                                                                    newPageProgressIndicatorBuilder:
                                                                        (_) =>
                                                                            _buildHomeCarouselLoading(
                                                                      message:
                                                                          'Chargement...',
                                                                    ),
                                                                    firstPageErrorIndicatorBuilder:
                                                                        (_) =>
                                                                            _buildHomeCarouselError(
                                                                      error: _model
                                                                          .listViewPagingController7
                                                                          ?.error,
                                                                      onRetry: () => _model
                                                                          .listViewPagingController7
                                                                          ?.refresh(),
                                                                    ),
                                                                    newPageErrorIndicatorBuilder:
                                                                        (_) =>
                                                                            _buildHomeCarouselError(
                                                                      error: _model
                                                                          .listViewPagingController7
                                                                          ?.error,
                                                                      onRetry: () => _model
                                                                          .listViewPagingController7
                                                                          ?.refresh(),
                                                                    ),
                                                                    noItemsFoundIndicatorBuilder:
                                                                        (_) =>
                                                                            const ListEmptyComponentWidget(
                                                                      title:
                                                                          'Aucun jeux',
                                                                      description:
                                                                          ' ',
                                                                    ),
                                                                    itemBuilder:
                                                                        (context,
                                                                            _,
                                                                            listViewIndex) {
                                                                      final listViewGamesRecord = _model
                                                                          .listViewPagingController7!
                                                                          .itemList![listViewIndex];
                                                                      if (!_isGameVisibleForPlayer(
                                                                          listViewGamesRecord)) {
                                                                        return const SizedBox
                                                                            .shrink();
                                                                      }
                                                                      return FutureBuilder<
                                                                          EnseignesRecord>(
                                                                        future:
                                                                            _getCachedEnseigneFuture(listViewGamesRecord.enseigneId!),
                                                                        builder:
                                                                            (context,
                                                                                enseigneSnapshot) {
                                                                          final enseigne =
                                                                              enseigneSnapshot.data;
                                                                          return _buildHomeGameCard(
                                                                            game:
                                                                                listViewGamesRecord,
                                                                            enseigne:
                                                                                enseigne,
                                                                            prizeText: listViewGamesRecord.prizeValue == 0
                                                                                ? 'Gains instantan\u00E9s'
                                                                                : _formatEuroAmount(listViewGamesRecord.prizeValue),
                                                                            endDateText: listViewGamesRecord.endDate != null
                                                                                ? "Jusqu'au : ${dateTimeFormat('d/M/y', listViewGamesRecord.endDate, locale: FFLocalizations.of(context).languageCode)}"
                                                                                : "Jusqu'au : -",
                                                                            onTap:
                                                                                () async {
                                                                              await _openGameDetails(listViewGamesRecord);
                                                                            },
                                                                          );
                                                                        },
                                                                      );
                                                                    },
                                                                  ),
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                      _buildMerchantReferralZone(
                                                          context),
                                                      _buildAdHomeReferralBannerZone(
                                                          context),
                                                    ].divide(const SizedBox(
                                                        height: 3.0)),
                                                  ),
                                                );
                                              }
                                            },
                                          );
                                        } else {
                                          _logHomeUserContext(
                                            branchName: 'prize_value_filtered',
                                            isMinor: false,
                                          );
                                          _runHomeBranchDiagnostics(
                                            branchName: 'prize_value_filtered',
                                          );
                                          return RefreshIndicator(
                                            key: const Key(
                                                'RefreshIndicator_jug9m9tx'),
                                            onRefresh: _refreshHomeContent,
                                            child: SingleChildScrollView(
                                              physics:
                                                  const AlwaysScrollableScrollPhysics(),
                                              child: Column(
                                                mainAxisSize: MainAxisSize.max,
                                                children: [
                                                  _buildActiveAnimationsSection(
                                                    context,
                                                  ),
                                                  Container(
                                                    width: double.infinity,
                                                    decoration:
                                                        const BoxDecoration(),
                                                    child: Column(
                                                      mainAxisSize:
                                                          MainAxisSize.max,
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .stretch,
                                                      children: [
                                                        Text(
                                                          'JEUX \u00C0 LA UNE',
                                                          style: FlutterFlowTheme
                                                                  .of(context)
                                                              .titleLarge
                                                              .override(
                                                                font: GoogleFonts
                                                                    .interTight(
                                                                  fontWeight: FlutterFlowTheme.of(
                                                                          context)
                                                                      .titleLarge
                                                                      .fontWeight,
                                                                  fontStyle: FlutterFlowTheme.of(
                                                                          context)
                                                                      .titleLarge
                                                                      .fontStyle,
                                                                ),
                                                                fontSize: 20.0,
                                                                letterSpacing:
                                                                    0.0,
                                                                fontWeight: FlutterFlowTheme.of(
                                                                        context)
                                                                    .titleLarge
                                                                    .fontWeight,
                                                                fontStyle: FlutterFlowTheme.of(
                                                                        context)
                                                                    .titleLarge
                                                                    .fontStyle,
                                                              ),
                                                        ),
                                                        Builder(
                                                          builder: (context) {
                                                            _logHomeQueryBranch(
                                                              sectionName:
                                                                  'featured',
                                                              branchName:
                                                                  'prize_value_filtered',
                                                              clauses: const [
                                                                'hasWinner == false',
                                                                'prize_value > 0',
                                                                'orderBy prize_value desc',
                                                              ],
                                                            );
                                                            final featuredController =
                                                                _model
                                                                    .setListViewController8(
                                                              GamesRecord
                                                                  .collection
                                                                  .where(
                                                                    'hasWinner',
                                                                    isEqualTo:
                                                                        false,
                                                                  )
                                                                  .where(
                                                                    'prize_value',
                                                                    isGreaterThan:
                                                                        0,
                                                                  )
                                                                  .orderBy(
                                                                      'prize_value',
                                                                      descending:
                                                                          true),
                                                            );
                                                            final featuredGames =
                                                                (featuredController
                                                                            .itemList ??
                                                                        const <GamesRecord>[])
                                                                    .where(
                                                                        _isGameVisibleForPlayer)
                                                                    .toList();

                                                            if (featuredController
                                                                    .itemList !=
                                                                null) {
                                                              return Container(
                                                                width: double
                                                                    .infinity,
                                                                height: AppStyles
                                                                    .gameCardHeight,
                                                                decoration:
                                                                    const BoxDecoration(),
                                                                child:
                                                                    _buildFeaturedGamesCarousel(
                                                                  context,
                                                                  featuredGames,
                                                                  'À la une',
                                                                ),
                                                              );
                                                            }

                                                            return const SizedBox
                                                                .shrink();
                                                          },
                                                        ),
                                                        if (_model
                                                                .listViewPagingController8
                                                                ?.itemList ==
                                                            null)
                                                          Container(
                                                            width:
                                                                double.infinity,
                                                            height: AppStyles
                                                                    .gameCardHeight +
                                                                8.0,
                                                            decoration:
                                                                const BoxDecoration(),
                                                            child: PagedListView<
                                                                DocumentSnapshot<
                                                                    Object?>?,
                                                                GamesRecord>.separated(
                                                              pagingController:
                                                                  _model
                                                                      .setListViewController8(
                                                                GamesRecord
                                                                    .collection
                                                                    .where(
                                                                      'hasWinner',
                                                                      isEqualTo:
                                                                          false,
                                                                    )
                                                                    .where(
                                                                      'prize_value',
                                                                      isGreaterThan:
                                                                          0,
                                                                    )
                                                                    .orderBy(
                                                                        'prize_value',
                                                                        descending:
                                                                            true),
                                                              ),
                                                              padding:
                                                                  EdgeInsets
                                                                      .zero,
                                                              primary: false,
                                                              reverse: false,
                                                              scrollDirection:
                                                                  Axis.horizontal,
                                                              separatorBuilder:
                                                                  (context,
                                                                      separatorIndex) {
                                                                final items = _model
                                                                        .listViewPagingController8
                                                                        ?.itemList ??
                                                                    const <GamesRecord>[];
                                                                final currentItemVisible = separatorIndex <
                                                                        items
                                                                            .length &&
                                                                    _isGameVisibleForPlayer(
                                                                        items[
                                                                            separatorIndex]);
                                                                final nextItemVisible = separatorIndex +
                                                                            1 <
                                                                        items
                                                                            .length &&
                                                                    _isGameVisibleForPlayer(items[
                                                                        separatorIndex +
                                                                            1]);

                                                                if (!currentItemVisible ||
                                                                    !nextItemVisible) {
                                                                  return const SizedBox
                                                                      .shrink();
                                                                }

                                                                return const SizedBox(
                                                                  width:
                                                                      _homeHorizontalCardGap,
                                                                );
                                                              },
                                                              builderDelegate:
                                                                  PagedChildBuilderDelegate<
                                                                      GamesRecord>(
                                                                // Customize what your widget looks like when it's loading the first page.
                                                                firstPageProgressIndicatorBuilder:
                                                                    (_) =>
                                                                        _buildHomeCarouselLoading(),
                                                                // Customize what your widget looks like when it's loading another page.
                                                                newPageProgressIndicatorBuilder:
                                                                    (_) =>
                                                                        _buildHomeCarouselLoading(
                                                                  message:
                                                                      'Chargement...',
                                                                ),
                                                                firstPageErrorIndicatorBuilder:
                                                                    (_) =>
                                                                        _buildHomeCarouselError(
                                                                  error: _model
                                                                      .listViewPagingController8
                                                                      ?.error,
                                                                  onRetry: () => _model
                                                                      .listViewPagingController8
                                                                      ?.refresh(),
                                                                ),
                                                                newPageErrorIndicatorBuilder:
                                                                    (_) =>
                                                                        _buildHomeCarouselError(
                                                                  error: _model
                                                                      .listViewPagingController8
                                                                      ?.error,
                                                                  onRetry: () => _model
                                                                      .listViewPagingController8
                                                                      ?.refresh(),
                                                                ),
                                                                noItemsFoundIndicatorBuilder:
                                                                    (_) =>
                                                                        const SizedBox(
                                                                  height: AppStyles
                                                                      .gameCardHeight,
                                                                  child:
                                                                      ListEmptyComponentWidget(
                                                                    title:
                                                                        'Liste vide',
                                                                    description:
                                                                        'Il n\'y a pas de jeux pour le moment',
                                                                  ),
                                                                ),
                                                                itemBuilder:
                                                                    (context, _,
                                                                        listViewIndex) {
                                                                  final listViewGamesRecord = _model
                                                                          .listViewPagingController8!
                                                                          .itemList![
                                                                      listViewIndex];
                                                                  if (!_isGameVisibleForPlayer(
                                                                      listViewGamesRecord)) {
                                                                    return const SizedBox
                                                                        .shrink();
                                                                  }
                                                                  return FutureBuilder<
                                                                      EnseignesRecord>(
                                                                    future: _getCachedEnseigneFuture(
                                                                        listViewGamesRecord
                                                                            .enseigneId!),
                                                                    builder:
                                                                        (context,
                                                                            enseigneSnapshot) {
                                                                      final enseigne =
                                                                          enseigneSnapshot
                                                                              .data;
                                                                      return _buildHomeGameCard(
                                                                        game:
                                                                            listViewGamesRecord,
                                                                        enseigne:
                                                                            enseigne,
                                                                        prizeText: listViewGamesRecord.prizeValue ==
                                                                                0
                                                                            ? 'Gains instantan\u00E9s'
                                                                            : _formatEuroAmount(listViewGamesRecord.prizeValue),
                                                                        endDateText: listViewGamesRecord.endDate !=
                                                                                null
                                                                            ? 'Jusqu\'au : ${dateTimeFormat('d/M/y', listViewGamesRecord.endDate, locale: FFLocalizations.of(context).languageCode)}'
                                                                            : 'Jusqu\'au : -',
                                                                        onTap:
                                                                            () async {
                                                                          await _openGameDetails(
                                                                              listViewGamesRecord);
                                                                        },
                                                                      );
                                                                    },
                                                                  );
                                                                },
                                                              ),
                                                            ),
                                                          ),
                                                      ].divide(const SizedBox(
                                                          height: 5.0)),
                                                    ),
                                                  ),
                                                  _buildAdHomeBannerZone(
                                                      context),
                                                  _buildReferralGamesZone(
                                                      context),
                                                  Container(
                                                    width: double.infinity,
                                                    decoration:
                                                        const BoxDecoration(),
                                                    child: Column(
                                                      mainAxisSize:
                                                          MainAxisSize.max,
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .stretch,
                                                      children: [
                                                        Padding(
                                                          padding:
                                                              const EdgeInsetsDirectional
                                                                  .only(
                                                            start:
                                                                _homeSectionTitleLeftInset,
                                                          ),
                                                          child: Text(
                                                            'NOUVEAUT\u00C9S',
                                                            style: FlutterFlowTheme
                                                                    .of(context)
                                                                .titleLarge
                                                                .override(
                                                                  font: GoogleFonts
                                                                      .interTight(
                                                                    fontWeight: FlutterFlowTheme.of(
                                                                            context)
                                                                        .titleLarge
                                                                        .fontWeight,
                                                                    fontStyle: FlutterFlowTheme.of(
                                                                            context)
                                                                        .titleLarge
                                                                        .fontStyle,
                                                                  ),
                                                                  letterSpacing:
                                                                      0.0,
                                                                  fontWeight: FlutterFlowTheme.of(
                                                                          context)
                                                                      .titleLarge
                                                                      .fontWeight,
                                                                  fontStyle: FlutterFlowTheme.of(
                                                                          context)
                                                                      .titleLarge
                                                                      .fontStyle,
                                                                ),
                                                          ),
                                                        ),
                                                        Container(
                                                          width:
                                                              double.infinity,
                                                          height: AppStyles
                                                                  .gameCardHeight +
                                                              8.0,
                                                          decoration:
                                                              const BoxDecoration(
                                                            color: Colors
                                                                .transparent,
                                                          ),
                                                          child: Builder(
                                                            builder: (context) {
                                                              final newController =
                                                                  _model
                                                                      .setListViewController9(
                                                                GamesRecord
                                                                    .collection
                                                                    .where(
                                                                      'hasWinner',
                                                                      isEqualTo:
                                                                          false,
                                                                    )
                                                                    .orderBy(
                                                                        'created_time',
                                                                        descending:
                                                                            true),
                                                              );
                                                              final visibleGames =
                                                                  (newController
                                                                              .itemList ??
                                                                          const <GamesRecord>[])
                                                                      .where(
                                                                          _isGameVisibleForPlayer)
                                                                      .toList();
                                                              _logHomeGamesSection(
                                                                'nouveautés',
                                                                newController
                                                                        .itemList ??
                                                                    const <GamesRecord>[],
                                                                visibleGames,
                                                              );

                                                              if (newController
                                                                      .itemList !=
                                                                  null) {
                                                                return _buildHomeGamesCarousel(
                                                                  context,
                                                                  visibleGames,
                                                                  sectionName:
                                                                      'Nouveautés',
                                                                  emptyTitle:
                                                                      'Aucune nouveaut\u00E9',
                                                                  emptyDescription:
                                                                      'Votre liste est actuellement vide',
                                                                );
                                                              }

                                                              return const SizedBox
                                                                  .shrink();
                                                            },
                                                          ),
                                                        ),
                                                        if (_model
                                                                .listViewPagingController9
                                                                ?.itemList ==
                                                            null)
                                                          Container(
                                                            width:
                                                                double.infinity,
                                                            height: AppStyles
                                                                .gameCardHeight,
                                                            decoration:
                                                                const BoxDecoration(
                                                              color: Colors
                                                                  .transparent,
                                                            ),
                                                            child: PagedListView<
                                                                DocumentSnapshot<
                                                                    Object?>?,
                                                                GamesRecord>.separated(
                                                              pagingController:
                                                                  _model
                                                                      .setListViewController9(
                                                                GamesRecord
                                                                    .collection
                                                                    .where(
                                                                      'hasWinner',
                                                                      isEqualTo:
                                                                          false,
                                                                    )
                                                                    .orderBy(
                                                                        'created_time',
                                                                        descending:
                                                                            true),
                                                              ),
                                                              padding:
                                                                  const EdgeInsets
                                                                      .only(
                                                                      right:
                                                                          20.0),
                                                              primary: false,
                                                              reverse: false,
                                                              scrollDirection:
                                                                  Axis.horizontal,
                                                              separatorBuilder:
                                                                  (context,
                                                                      separatorIndex) {
                                                                final items = _model
                                                                        .listViewPagingController9
                                                                        ?.itemList ??
                                                                    const <GamesRecord>[];
                                                                final currentItemVisible = separatorIndex <
                                                                        items
                                                                            .length &&
                                                                    _isGameVisibleForPlayer(
                                                                        items[
                                                                            separatorIndex]);
                                                                final nextItemVisible = separatorIndex +
                                                                            1 <
                                                                        items
                                                                            .length &&
                                                                    _isGameVisibleForPlayer(items[
                                                                        separatorIndex +
                                                                            1]);

                                                                if (!currentItemVisible ||
                                                                    !nextItemVisible) {
                                                                  return const SizedBox
                                                                      .shrink();
                                                                }

                                                                return const SizedBox(
                                                                  width:
                                                                      _homeHorizontalCardGap,
                                                                );
                                                              },
                                                              builderDelegate:
                                                                  PagedChildBuilderDelegate<
                                                                      GamesRecord>(
                                                                // Customize what your widget looks like when it's loading the first page.
                                                                firstPageProgressIndicatorBuilder:
                                                                    (_) =>
                                                                        _buildHomeCarouselLoading(),
                                                                // Customize what your widget looks like when it's loading another page.
                                                                newPageProgressIndicatorBuilder:
                                                                    (_) =>
                                                                        _buildHomeCarouselLoading(
                                                                  message:
                                                                      'Chargement...',
                                                                ),
                                                                firstPageErrorIndicatorBuilder:
                                                                    (_) =>
                                                                        _buildHomeCarouselError(
                                                                  error: _model
                                                                      .listViewPagingController9
                                                                      ?.error,
                                                                  onRetry: () => _model
                                                                      .listViewPagingController9
                                                                      ?.refresh(),
                                                                ),
                                                                newPageErrorIndicatorBuilder:
                                                                    (_) =>
                                                                        _buildHomeCarouselError(
                                                                  error: _model
                                                                      .listViewPagingController9
                                                                      ?.error,
                                                                  onRetry: () => _model
                                                                      .listViewPagingController9
                                                                      ?.refresh(),
                                                                ),
                                                                noItemsFoundIndicatorBuilder:
                                                                    (_) =>
                                                                        const ListEmptyComponentWidget(
                                                                  title:
                                                                      'Aucune nouveaut\u00E9',
                                                                  description:
                                                                      'Votre liste est actuellement vide',
                                                                ),
                                                                itemBuilder:
                                                                    (context, _,
                                                                        listViewIndex) {
                                                                  final listViewGamesRecord = _model
                                                                          .listViewPagingController9!
                                                                          .itemList![
                                                                      listViewIndex];
                                                                  if (!_isGameVisibleForPlayer(
                                                                      listViewGamesRecord)) {
                                                                    return const SizedBox
                                                                        .shrink();
                                                                  }
                                                                  return FutureBuilder<
                                                                      EnseignesRecord>(
                                                                    future: _getCachedEnseigneFuture(
                                                                        listViewGamesRecord
                                                                            .enseigneId!),
                                                                    builder:
                                                                        (context,
                                                                            enseigneSnapshot) {
                                                                      final enseigne =
                                                                          enseigneSnapshot
                                                                              .data;
                                                                      return _buildHomeGameCard(
                                                                        game:
                                                                            listViewGamesRecord,
                                                                        enseigne:
                                                                            enseigne,
                                                                        prizeText: listViewGamesRecord.prizeValue ==
                                                                                0
                                                                            ? 'Gains instantan\u00E9s'
                                                                            : _formatEuroAmount(listViewGamesRecord.prizeValue),
                                                                        endDateText: listViewGamesRecord.endDate !=
                                                                                null
                                                                            ? 'Jusqu\'au : ${dateTimeFormat('d/M/y', listViewGamesRecord.endDate, locale: FFLocalizations.of(context).languageCode)}'
                                                                            : 'Jusqu\'au : -',
                                                                        onTap:
                                                                            () async {
                                                                          await _openGameDetails(
                                                                              listViewGamesRecord);
                                                                        },
                                                                      );
                                                                    },
                                                                  );
                                                                },
                                                              ),
                                                            ),
                                                          ),
                                                      ].divide(const SizedBox(
                                                          height: 5.0)),
                                                    ),
                                                  ),
                                                  Container(
                                                    decoration:
                                                        const BoxDecoration(),
                                                    child: Builder(
                                                      builder: (context) {
                                                        final endingController =
                                                            _model
                                                                .setListViewController10(
                                                          GamesRecord.collection
                                                              .where(
                                                                'hasWinner',
                                                                isEqualTo:
                                                                    false,
                                                              )
                                                              .orderBy(
                                                                  'end_date'),
                                                        );
                                                        final visibleGames =
                                                            (endingController
                                                                        .itemList ??
                                                                    const <GamesRecord>[])
                                                                .where(
                                                                    _isGameVisibleForPlayer)
                                                                .toList();
                                                        _logHomeGamesSection(
                                                          'bientôt finis',
                                                          endingController
                                                                  .itemList ??
                                                              const <GamesRecord>[],
                                                          visibleGames,
                                                        );

                                                        if (endingController
                                                                .itemList !=
                                                            null) {
                                                          return Column(
                                                            mainAxisSize:
                                                                MainAxisSize
                                                                    .max,
                                                            crossAxisAlignment:
                                                                CrossAxisAlignment
                                                                    .stretch,
                                                            children: [
                                                              Text(
                                                                'BIENT\u00D4T FINIS',
                                                                style: FlutterFlowTheme.of(
                                                                        context)
                                                                    .titleLarge
                                                                    .override(
                                                                      font: GoogleFonts
                                                                          .interTight(
                                                                        fontWeight: FlutterFlowTheme.of(context)
                                                                            .titleLarge
                                                                            .fontWeight,
                                                                        fontStyle: FlutterFlowTheme.of(context)
                                                                            .titleLarge
                                                                            .fontStyle,
                                                                      ),
                                                                      letterSpacing:
                                                                          0.0,
                                                                      fontWeight: FlutterFlowTheme.of(
                                                                              context)
                                                                          .titleLarge
                                                                          .fontWeight,
                                                                      fontStyle: FlutterFlowTheme.of(
                                                                              context)
                                                                          .titleLarge
                                                                          .fontStyle,
                                                                    ),
                                                              ),
                                                              Container(
                                                                width: double
                                                                    .infinity,
                                                                height: AppStyles
                                                                    .gameCardHeight,
                                                                decoration:
                                                                    const BoxDecoration(
                                                                  color: Colors
                                                                      .transparent,
                                                                ),
                                                                child:
                                                                    _buildHomeGamesCarousel(
                                                                  context,
                                                                  visibleGames,
                                                                  sectionName:
                                                                      'Bientôt finis',
                                                                  emptyTitle:
                                                                      'Aucun jeux',
                                                                  emptyDescription:
                                                                      ' ',
                                                                ),
                                                              ),
                                                            ].divide(
                                                                const SizedBox(
                                                                    height:
                                                                        5.0)),
                                                          );
                                                        }

                                                        return const SizedBox
                                                            .shrink();
                                                      },
                                                    ),
                                                  ),
                                                  if (_model
                                                          .listViewPagingController10
                                                          ?.itemList ==
                                                      null)
                                                    Container(
                                                      decoration:
                                                          const BoxDecoration(),
                                                      child: Column(
                                                        mainAxisSize:
                                                            MainAxisSize.max,
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .stretch,
                                                        children: [
                                                          Text(
                                                            'BIENT\u00D4T FINIS',
                                                            style: FlutterFlowTheme
                                                                    .of(context)
                                                                .titleLarge
                                                                .override(
                                                                  font: GoogleFonts
                                                                      .interTight(
                                                                    fontWeight: FlutterFlowTheme.of(
                                                                            context)
                                                                        .titleLarge
                                                                        .fontWeight,
                                                                    fontStyle: FlutterFlowTheme.of(
                                                                            context)
                                                                        .titleLarge
                                                                        .fontStyle,
                                                                  ),
                                                                  letterSpacing:
                                                                      0.0,
                                                                  fontWeight: FlutterFlowTheme.of(
                                                                          context)
                                                                      .titleLarge
                                                                      .fontWeight,
                                                                  fontStyle: FlutterFlowTheme.of(
                                                                          context)
                                                                      .titleLarge
                                                                      .fontStyle,
                                                                ),
                                                          ),
                                                          Container(
                                                            width:
                                                                double.infinity,
                                                            height: AppStyles
                                                                    .gameCardHeight +
                                                                8.0,
                                                            decoration:
                                                                const BoxDecoration(
                                                              color: Colors
                                                                  .transparent,
                                                            ),
                                                            child: PagedListView<
                                                                DocumentSnapshot<
                                                                    Object?>?,
                                                                GamesRecord>.separated(
                                                              pagingController:
                                                                  _model
                                                                      .setListViewController10(
                                                                GamesRecord
                                                                    .collection
                                                                    .where(
                                                                      'hasWinner',
                                                                      isEqualTo:
                                                                          false,
                                                                    )
                                                                    .orderBy(
                                                                        'end_date'),
                                                              ),
                                                              padding:
                                                                  const EdgeInsets
                                                                      .only(
                                                                      right:
                                                                          20.0),
                                                              primary: false,
                                                              reverse: false,
                                                              scrollDirection:
                                                                  Axis.horizontal,
                                                              separatorBuilder:
                                                                  (context,
                                                                      separatorIndex) {
                                                                final items = _model
                                                                        .listViewPagingController10
                                                                        ?.itemList ??
                                                                    const <GamesRecord>[];
                                                                final currentItemVisible = separatorIndex <
                                                                        items
                                                                            .length &&
                                                                    _isGameVisibleForPlayer(
                                                                        items[
                                                                            separatorIndex]);
                                                                final nextItemVisible = separatorIndex +
                                                                            1 <
                                                                        items
                                                                            .length &&
                                                                    _isGameVisibleForPlayer(items[
                                                                        separatorIndex +
                                                                            1]);

                                                                if (!currentItemVisible ||
                                                                    !nextItemVisible) {
                                                                  return const SizedBox
                                                                      .shrink();
                                                                }

                                                                return const SizedBox(
                                                                  width:
                                                                      _homeHorizontalCardGap,
                                                                );
                                                              },
                                                              builderDelegate:
                                                                  PagedChildBuilderDelegate<
                                                                      GamesRecord>(
                                                                // Customize what your widget looks like when it's loading the first page.
                                                                firstPageProgressIndicatorBuilder:
                                                                    (_) =>
                                                                        _buildHomeCarouselLoading(),
                                                                // Customize what your widget looks like when it's loading another page.
                                                                newPageProgressIndicatorBuilder:
                                                                    (_) =>
                                                                        _buildHomeCarouselLoading(
                                                                  message:
                                                                      'Chargement...',
                                                                ),
                                                                firstPageErrorIndicatorBuilder:
                                                                    (_) =>
                                                                        _buildHomeCarouselError(
                                                                  error: _model
                                                                      .listViewPagingController10
                                                                      ?.error,
                                                                  onRetry: () => _model
                                                                      .listViewPagingController10
                                                                      ?.refresh(),
                                                                ),
                                                                newPageErrorIndicatorBuilder:
                                                                    (_) =>
                                                                        _buildHomeCarouselError(
                                                                  error: _model
                                                                      .listViewPagingController10
                                                                      ?.error,
                                                                  onRetry: () => _model
                                                                      .listViewPagingController10
                                                                      ?.refresh(),
                                                                ),
                                                                noItemsFoundIndicatorBuilder:
                                                                    (_) =>
                                                                        const ListEmptyComponentWidget(
                                                                  title:
                                                                      'Aucun jeux',
                                                                  description:
                                                                      ' ',
                                                                ),
                                                                itemBuilder:
                                                                    (context, _,
                                                                        listViewIndex) {
                                                                  final listViewGamesRecord = _model
                                                                          .listViewPagingController10!
                                                                          .itemList![
                                                                      listViewIndex];
                                                                  if (!_isGameVisibleForPlayer(
                                                                      listViewGamesRecord)) {
                                                                    return const SizedBox
                                                                        .shrink();
                                                                  }
                                                                  return FutureBuilder<
                                                                      EnseignesRecord>(
                                                                    future: _getCachedEnseigneFuture(
                                                                        listViewGamesRecord
                                                                            .enseigneId!),
                                                                    builder:
                                                                        (context,
                                                                            enseigneSnapshot) {
                                                                      final enseigne =
                                                                          enseigneSnapshot
                                                                              .data;
                                                                      return _buildHomeGameCard(
                                                                        game:
                                                                            listViewGamesRecord,
                                                                        enseigne:
                                                                            enseigne,
                                                                        prizeText: listViewGamesRecord.prizeValue ==
                                                                                0
                                                                            ? 'Gains instantan\u00E9s'
                                                                            : _formatEuroAmount(listViewGamesRecord.prizeValue),
                                                                        endDateText: listViewGamesRecord.endDate !=
                                                                                null
                                                                            ? 'Jusqu\'au : ${dateTimeFormat('d/M/y', listViewGamesRecord.endDate, locale: FFLocalizations.of(context).languageCode)}'
                                                                            : 'Jusqu\'au : -',
                                                                        onTap:
                                                                            () async {
                                                                          await _openGameDetails(
                                                                              listViewGamesRecord);
                                                                        },
                                                                      );
                                                                    },
                                                                  );
                                                                },
                                                              ),
                                                            ),
                                                          ),
                                                        ].divide(const SizedBox(
                                                            height: 5.0)),
                                                      ),
                                                    ),
                                                  _buildDrawnReferralGameZone(
                                                      context),
                                                  _buildMerchantReferralZone(
                                                      context),
                                                  _buildAdHomeReferralBannerZone(
                                                      context),
                                                ].divide(const SizedBox(
                                                    height: 3.0)),
                                              ),
                                            ),
                                          );
                                        }
                                      },
                                    ),
                                  ),
                                ),
                            ].divide(const SizedBox(height: 20.0)),
                          ),
                        ),
                      ),
                      Align(
                        alignment: const AlignmentDirectional(0.0, 1.0),
                        child: wrapWithModel(
                          model: _model.customNavBarJoueurModel,
                          updateCallback: () => safeSetState(() {}),
                          child: const CustomNavBarJoueurWidget(
                            indexActive: 1,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // Rappel discret "Bonus fidelite", pastille ronde a cheval
              // entre le header (fixe) et le corps de l'app, sous la
              // pastille "chances". Ne s'affiche que si un bonus est actif
              // (voir _buildBonusReminderBadge / _selectedActiveBonusState).
              Positioned(
                top: -18.0,
                right: 24.0,
                child: _buildBonusReminderBadge(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Une carte de la rubrique "Scans en boutique" (animation multi-commerçants
/// ou jeu qr_only mono-commerçant), avec sa date de fin pour le tri
/// chronologique commun aux deux types.
class _ActiveShowcaseEntry {
  const _ActiveShowcaseEntry({
    required this.sortDate,
    required this.builder,
  });

  final DateTime sortDate;
  final Widget Function() builder;
}
