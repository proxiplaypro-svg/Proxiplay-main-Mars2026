/// Valeur d'un lot en euros (champ `prize_value` des jeux, du jeu du
/// parrainage et du lot du parrainage commercant) : « 50 € », « 12,5 € ».
/// Meme rendu que le badge de la carte du jeu du parrainage (extrait de
/// ReferralGameCard, comportement inchange). Chaine vide si la valeur est
/// absente, illisible ou nulle.
String formatEuroPrizeValue(Object? rawValue) {
  final prizeValue = rawValue is num
      ? rawValue.toDouble()
      : double.tryParse(rawValue?.toString().replaceAll(',', '.') ?? '');
  if (prizeValue == null || !prizeValue.isFinite || prizeValue <= 0) {
    return '';
  }
  final decimals = prizeValue == prizeValue.roundToDouble()
      ? ''
      : prizeValue.toStringAsFixed(2).split('.').last.replaceFirst(
            RegExp(r'0+$'),
            '',
          );
  final euros = prizeValue.truncate();
  return decimals.isEmpty ? '$euros €' : '$euros,$decimals €';
}
