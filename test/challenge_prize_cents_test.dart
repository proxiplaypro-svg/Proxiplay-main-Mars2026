import 'package:flutter_test/flutter_test.dart';
import 'package:proxi_play/components/monthly_challenge_banner_widget.dart';
import 'package:proxi_play/models/monthly_challenge_models.dart';

void main() {
  test('valeur du lot affichée avec les centimes (point 8)', () {
    expect(formatChallengePrizeValue(50), '50 €');
    expect(formatChallengePrizeValue(11.9), '11,90 €');
    expect(formatChallengePrizeValue(11.95), '11,95 €');
    expect(formatChallengePrizeValue(0.5), '0,50 €');
    expect(formatChallengePrizeValue(19.999), '20 €');
    expect(formatChallengePrizeValue(0), '');
    expect(formatChallengePrizeValue(-3), '');
  });

  test('le serveur peut renvoyer des centimes : ils ne sont plus tronqués', () {
    final state = MonthlyChallengeStateViewModel.fromMap({'prizeValue': 11.9});
    expect(state.prizeValue, 11.9);
    final config = MonthlyChallengeConfigModel.fromMap({'prize_value': 24.5});
    expect(config.prizeValue, 24.5);
    expect(config.toCallableMap()['prize_value'], 24.5);
    expect(MonthlyChallengeStateViewModel.fromMap({'prizeValue': 30}).prizeValue, 30);
    expect(MonthlyChallengeStateViewModel.fromMap({}).prizeValue, 0);
  });
}
