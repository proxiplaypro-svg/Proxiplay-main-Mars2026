import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// CGV commerçant : texte et version définis une seule fois côté app.
/// Doivent rester identiques aux constantes de
/// firebase/functions/merchant_cgv_acceptance.js (test
/// merchant_cgv_acceptance.test.js). Chaque constante tient sur une ligne,
/// entre guillemets doubles, pour que ce test puisse la relire.
const kMerchantCgvVersion = "2.1";
const kMerchantCgvCheckboxText = "J'ai lu et j'accepte les conditions générales de vente PROXIPLAY (version 2.1, applicables à compter du 1er décembre 2026).";
const kMerchantCgvUrl = "https://www.proxiplay.fr/legal-content/sections/CGV.pdf";

/// Partie du texte rendue comme lien vers [kMerchantCgvUrl].
const kMerchantCgvLinkText = 'conditions générales de vente';

/// Ouvre une URL ; injectable pour les tests.
typedef MerchantCgvUrlOpener = Future<bool> Function(Uri uri);

Future<bool> _defaultOpener(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

/// Origine de l'acceptation enregistrée côté serveur.
enum MerchantCgvSource { signup, login }

FirebaseFunctions _functions(FirebaseFunctions? functions) =>
    functions ?? FirebaseFunctions.instanceFor(region: 'us-central1');

/// Enregistre l'acceptation côté serveur (callable
/// recordMerchantCgvAcceptance, région us-central1). Seul le serveur écrit
/// users/{uid}.cgv_accepted_version et la trace pour l'admin. La version
/// envoyée est celle dont l'app affiche le texte : le serveur refuse si elle
/// diffère de la version en vigueur (app_config/merchant_contracts.cgv).
///
/// [version] : version affichée (par défaut [kMerchantCgvVersion]).
/// [clientAcceptedAtMs] et [attempt] : renseignés quand une acceptation en
/// attente est renvoyée (voir MerchantCgvPendingQueue).
Future<void> recordMerchantCgvAcceptance(
  MerchantCgvSource source, {
  FirebaseFunctions? functions,
  String version = kMerchantCgvVersion,
  int? clientAcceptedAtMs,
  int? attempt,
}) async {
  await _functions(functions)
      .httpsCallable('recordMerchantCgvAcceptance')
      .call(<String, dynamic>{
    'accepted': true,
    'source': source.name,
    'version': version,
    if (clientAcceptedAtMs != null) 'clientAcceptedAtMs': clientAcceptedAtMs,
    if (attempt != null) 'attempt': attempt,
  });
}

/// État de l'écran CGV bloquant à la connexion, fourni par le serveur
/// (l'app ne peut lire ni app_config/merchant_cgv_gate ni
/// app_config/merchant_contracts).
class MerchantCgvStatus {
  const MerchantCgvStatus({
    required this.gateEnabled,
    required this.currentVersion,
  });

  /// Écran fermé : état par défaut, et état retenu sur toute erreur.
  static const closed = MerchantCgvStatus(gateEnabled: false, currentVersion: '');

  final bool gateEnabled;
  final String currentVersion;
}

/// État utilisé par le routage (voir MerchantCgvStatusProvider).
typedef MerchantCgvStatusLoader = Future<MerchantCgvStatus> Function();

/// Appel brut de getMerchantCgvStatus, renvoyant la donnée de la réponse ;
/// injectable pour les tests.
typedef MerchantCgvStatusCall = Future<Object?> Function();

Future<Object?> _defaultStatusCall() async {
  final result = await _functions(null)
      .httpsCallable('getMerchantCgvStatus')
      .call<dynamic>();
  return result.data;
}

/// Lit l'état de l'écran CGV (callable getMerchantCgvStatus).
/// Renvoie null si l'appel échoue (fonction absente, erreur, délai
/// dépassé) : un échec n'est pas un état, il n'est jamais mis en cache. Une
/// réponse reçue mais inattendue donne l'écran fermé.
Future<MerchantCgvStatus?> fetchMerchantCgvStatusOrNull({
  MerchantCgvStatusCall? call,
  Duration timeout = const Duration(seconds: 8),
}) async {
  try {
    final data = await (call ?? _defaultStatusCall)().timeout(timeout);
    return parseMerchantCgvStatus(data);
  } catch (error) {
    debugPrint('[MerchantCgv][Status] unavailable: ${error.runtimeType}');
    return null;
  }
}

/// Comme [fetchMerchantCgvStatusOrNull], avec l'écran fermé en cas d'échec.
Future<MerchantCgvStatus> fetchMerchantCgvStatus({
  MerchantCgvStatusCall? call,
  Duration timeout = const Duration(seconds: 8),
}) async =>
    await fetchMerchantCgvStatusOrNull(call: call, timeout: timeout) ??
    MerchantCgvStatus.closed;

/// Réponse de getMerchantCgvStatus ; toute forme inattendue = écran fermé.
MerchantCgvStatus parseMerchantCgvStatus(Object? data) {
  if (data is! Map) return MerchantCgvStatus.closed;
  final enabled = data['gateEnabled'] == true;
  final version = data['currentVersion'];
  final currentVersion = version is String ? version.trim() : '';
  if (!enabled || currentVersion.isEmpty) {
    return MerchantCgvStatus(gateEnabled: false, currentVersion: currentVersion);
  }
  return MerchantCgvStatus(gateEnabled: true, currentVersion: currentVersion);
}

/// Cause d'un échec d'enregistrement, pour un message adapté.
enum MerchantCgvErrorKind {
  /// Fonction absente ou CGV en vigueur non configurées.
  unavailable,

  /// Compte non autorisé (pas commerçant, session expirée).
  denied,

  /// Réseau absent ou lent.
  network,

  /// Les CGV en vigueur ne sont pas celles affichées par cette version de l'app.
  outdatedApp,

  /// Autre erreur.
  unknown,
}

MerchantCgvErrorKind classifyMerchantCgvError(Object error) {
  if (error is FirebaseFunctionsException) {
    final details = error.details;
    final reason = details is Map ? details['reason'] : null;
    switch (error.code) {
      case 'not-found':
      case 'unimplemented':
        return MerchantCgvErrorKind.unavailable;
      case 'failed-precondition':
        if (reason == 'cgv_version_mismatch') {
          return MerchantCgvErrorKind.outdatedApp;
        }
        return MerchantCgvErrorKind.unavailable;
      case 'permission-denied':
      case 'unauthenticated':
        return MerchantCgvErrorKind.denied;
      case 'unavailable':
      case 'deadline-exceeded':
        return MerchantCgvErrorKind.network;
      default:
        return MerchantCgvErrorKind.unknown;
    }
  }
  // Fiche relue sans l'acceptation (voir MerchantCgvPageWidget).
  if (error is StateError) return MerchantCgvErrorKind.unknown;
  // Hors FirebaseFunctionsException (SocketException, TimeoutException...) :
  // la requête n'a pas abouti.
  return MerchantCgvErrorKind.network;
}

String merchantCgvErrorMessage(MerchantCgvErrorKind kind) {
  switch (kind) {
    case MerchantCgvErrorKind.unavailable:
      return 'L\'enregistrement des CGV est momentanément indisponible. Réessayez plus tard.';
    case MerchantCgvErrorKind.denied:
      return 'Ce compte ne permet pas d\'accepter les CGV commerçant. Reconnectez-vous ou contactez ProxiPlay.';
    case MerchantCgvErrorKind.network:
      return 'Votre acceptation n\'a pas pu être enregistrée. Vérifiez votre connexion puis réessayez.';
    case MerchantCgvErrorKind.outdatedApp:
      return 'Une nouvelle version des CGV est en vigueur. Mettez à jour l\'application pour l\'accepter.';
    case MerchantCgvErrorKind.unknown:
      return 'Votre acceptation n\'a pas pu être enregistrée. Réessayez dans quelques instants.';
  }
}

/// Texte de la case CGU / politique de confidentialité de l'inscription
/// commerçant (même formulation que l'ancienne case, liens cliquables).
const kMerchantLegalTermsPrefix = 'En cochant la case, vous acceptez nos ';
const kMerchantCguLinkText = 'conditions générales d\'utilisation';
const kMerchantLegalTermsMiddle = ' ainsi que notre ';
const kMerchantPrivacyLinkText = 'politique de confidentialité';
const kMerchantLegalTermsSuffix = '.';
const kMerchantLegalTermsText = kMerchantLegalTermsPrefix +
    kMerchantCguLinkText +
    kMerchantLegalTermsMiddle +
    kMerchantPrivacyLinkText +
    kMerchantLegalTermsSuffix;

/// Case CGU et politique de confidentialité (non précochée par l'appelant).
/// Un simple appui sur l'un des deux liens appelle [onOpenLegal] (page
/// LegalPage) sans cocher la case ; un appui sur le reste du texte coche ou
/// décoche la case.
class MerchantLegalTermsCheckbox extends StatefulWidget {
  const MerchantLegalTermsCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    required this.onOpenLegal,
    this.enabled = true,
    this.textStyle,
    this.accentColor,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final VoidCallback onOpenLegal;
  final bool enabled;
  final TextStyle? textStyle;
  final Color? accentColor;

  @override
  State<MerchantLegalTermsCheckbox> createState() =>
      _MerchantLegalTermsCheckboxState();
}

class _MerchantLegalTermsCheckboxState
    extends State<MerchantLegalTermsCheckbox> {
  late final TapGestureRecognizer _cguRecognizer;
  late final TapGestureRecognizer _privacyRecognizer;

  @override
  void initState() {
    super.initState();
    _cguRecognizer = TapGestureRecognizer()..onTap = _openLegal;
    _privacyRecognizer = TapGestureRecognizer()..onTap = _openLegal;
  }

  @override
  void dispose() {
    _cguRecognizer.dispose();
    _privacyRecognizer.dispose();
    super.dispose();
  }

  void _openLegal() => widget.onOpenLegal();

  void _toggle() {
    if (widget.enabled) widget.onChanged(!widget.value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseStyle =
        widget.textStyle ?? theme.textTheme.bodyMedium ?? const TextStyle();
    final accent = widget.accentColor ?? theme.colorScheme.primary;
    final linkStyle = baseStyle.copyWith(
      fontWeight: FontWeight.bold,
      decoration: TextDecoration.underline,
      color: accent,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Checkbox(
          key: const ValueKey('merchant_legal_terms_checkbox'),
          value: widget.value,
          onChanged: widget.enabled
              ? (newValue) => widget.onChanged(newValue ?? false)
              : null,
          activeColor: accent,
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _toggle,
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text.rich(
                key: const ValueKey('merchant_legal_terms_text'),
                TextSpan(
                  style: baseStyle,
                  children: [
                    const TextSpan(text: kMerchantLegalTermsPrefix),
                    TextSpan(
                      text: kMerchantCguLinkText,
                      style: linkStyle,
                      recognizer: _cguRecognizer,
                    ),
                    const TextSpan(text: kMerchantLegalTermsMiddle),
                    TextSpan(
                      text: kMerchantPrivacyLinkText,
                      style: linkStyle,
                      recognizer: _privacyRecognizer,
                    ),
                    const TextSpan(text: kMerchantLegalTermsSuffix),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Case « J'accepte les CGV » (non précochée par l'appelant). Un appui sur
/// « conditions générales de vente » ouvre le PDF ; un appui sur le reste du
/// texte coche ou décoche la case.
class MerchantCgvCheckbox extends StatefulWidget {
  const MerchantCgvCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.openUrl,
    this.textStyle,
    this.accentColor,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final bool enabled;
  final MerchantCgvUrlOpener? openUrl;

  /// Style du texte (thème de l'écran appelant) et couleur de la case et du lien.
  final TextStyle? textStyle;
  final Color? accentColor;

  @override
  State<MerchantCgvCheckbox> createState() => _MerchantCgvCheckboxState();
}

class _MerchantCgvCheckboxState extends State<MerchantCgvCheckbox> {
  late final TapGestureRecognizer _linkRecognizer;

  @override
  void initState() {
    super.initState();
    _linkRecognizer = TapGestureRecognizer()..onTap = _openCgv;
  }

  @override
  void dispose() {
    _linkRecognizer.dispose();
    super.dispose();
  }

  Future<void> _openCgv() async {
    try {
      await (widget.openUrl ?? _defaultOpener)(Uri.parse(kMerchantCgvUrl));
    } catch (_) {
      // Aucun navigateur disponible : la case reste utilisable.
    }
  }

  void _toggle() {
    if (widget.enabled) widget.onChanged(!widget.value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseStyle =
        widget.textStyle ?? theme.textTheme.bodyMedium ?? const TextStyle();
    final accent = widget.accentColor ?? theme.colorScheme.primary;
    final linkStart = kMerchantCgvCheckboxText.indexOf(kMerchantCgvLinkText);
    final linkEnd = linkStart + kMerchantCgvLinkText.length;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Checkbox(
          key: const ValueKey('merchant_cgv_checkbox'),
          value: widget.value,
          onChanged: widget.enabled
              ? (newValue) => widget.onChanged(newValue ?? false)
              : null,
          activeColor: accent,
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _toggle,
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text.rich(
                key: const ValueKey('merchant_cgv_text'),
                TextSpan(
                  style: baseStyle,
                  children: [
                    TextSpan(
                        text: kMerchantCgvCheckboxText.substring(0, linkStart)),
                    TextSpan(
                      text: kMerchantCgvLinkText,
                      style: baseStyle.copyWith(
                        fontWeight: FontWeight.bold,
                        decoration: TextDecoration.underline,
                        color: accent,
                      ),
                      recognizer: _linkRecognizer,
                    ),
                    TextSpan(text: kMerchantCgvCheckboxText.substring(linkEnd)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
