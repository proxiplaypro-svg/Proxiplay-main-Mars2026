/// Consigne affichée sous le code de récupération d'un lot, selon qui le
/// remet ([PrizesRecord.fulfillmentType] : merchant, platform, partner,
/// review). Un lot remis par ProxiPlay ne renvoie jamais vers le commerçant.
String prizeClaimInstruction(String fulfillmentType) {
  switch (fulfillmentType) {
    case 'merchant':
      return 'Présentez ce code au commerçant';
    case 'platform':
      return 'Communiquez ce code à ProxiPlay pour recevoir votre lot';
    default:
      return 'Conservez ce code : il vous sera demandé à la remise du lot';
  }
}
