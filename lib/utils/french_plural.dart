/// Accord en nombre à la française : singulier pour 0 et 1 (et toute valeur
/// inférieure à 2, comme 1,5), pluriel à partir de 2.
library;

bool isFrenchPlural(num count) => count >= 2;

/// « 0 lot », « 1 lot », « 2 lots » ; [plural] pour les pluriels irréguliers
/// (« jeu » / « jeux »).
String frenchPlural(num count, String singular, [String? plural]) =>
    isFrenchPlural(count) ? (plural ?? '${singular}s') : singular;

/// Le nombre suivi du mot accordé : « 1 jour », « 3 jours ».
String frenchCount(int count, String singular, [String? plural]) =>
    '$count ${frenchPlural(count, singular, plural)}';

/// Étiquette de tranche des statistiques du défi (« 0 », « 1 », « 2-5 »,
/// « 10+ ») suivie de « jour » accordé : une tranche reste au pluriel.
String dayBucketLabel(String label) {
  final single = int.tryParse(label.trim());
  if (single == null) return '$label jours';
  return frenchCount(single, 'jour');
}
