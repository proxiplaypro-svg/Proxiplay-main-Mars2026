import 'package:cloud_firestore/cloud_firestore.dart';

import '/utils/prize_value_format.dart';

/// Lot en cours du parrainage commercant (`app_config/merchant_referral.reward`),
/// la recompense du parrain. Meme structure que le lot d'un jeu :
/// `prize_description`, `prize_value` (en euros) et `prize_usage_deadline`
/// facultative (23 h 59 min 59 s, heure de Paris). Ecrit seulement par
/// l'Admin (adminSetMerchantReferralReward), lu ici sans nouvelle version de
/// l'app quand le lot change.
class MerchantReferralReward {
  const MerchantReferralReward({
    required this.description,
    required this.value,
    this.deadline,
  });

  final String description;
  final double value;

  /// Date limite d'utilisation du bon, ou null (comme les autres lots).
  final DateTime? deadline;

  /// « 50 € », meme rendu que la valeur des autres lots.
  String get valueText => formatEuroPrizeValue(value);
}

/// Texte affiche quand aucun lot valide n'est lisible.
const String kMerchantReferralRewardFallback =
    'Un bon cadeau, voir l’offre en cours';

DateTime? _readDate(Object? value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return null;
}

/// Lot en cours, seulement s'il est valide : existant, complet, et date
/// limite (si presente) non depassee. Meme regle que le serveur
/// (merchant_referral_reward.js, readCurrentReward). Sinon null : l'app
/// affiche le texte de secours.
MerchantReferralReward? readMerchantReferralReward(
  Map<String, dynamic>? config, {
  DateTime? now,
}) {
  final raw = config?['reward'];
  if (raw is! Map) return null;
  final description = (raw['prize_description'] as Object?)?.toString().trim() ?? '';
  final value = raw['prize_value'];
  if (description.isEmpty || value is! num || !value.isFinite || value <= 0) {
    return null;
  }
  final rawDeadline = raw['prize_usage_deadline'];
  final deadline = _readDate(rawDeadline);
  if (rawDeadline != null && deadline == null) return null;
  if (deadline != null && deadline.isBefore(now ?? DateTime.now())) return null;
  return MerchantReferralReward(
    description: description,
    value: value.toDouble(),
    deadline: deadline,
  );
}

/// Phrase d'accessibilite et d'accroche : « 50 € : Carte cadeau ... ».
String merchantReferralRewardHeadline(MerchantReferralReward? reward) {
  if (reward == null) return kMerchantReferralRewardFallback;
  final valueText = reward.valueText;
  return valueText.isEmpty
      ? reward.description
      : '$valueText : ${reward.description}';
}
