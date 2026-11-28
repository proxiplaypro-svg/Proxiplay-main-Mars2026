import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proxi_play/auth/firebase_auth/account_routing_logic.dart';
import 'package:proxi_play/backend/schema/enums/enums.dart';
import 'package:proxi_play/utils/merchant_cgv.dart';

void main() {
  group('constantes CGV', () {
    test('texte validé, version 2.1 et lien du PDF', () {
      expect(kMerchantCgvVersion, '2.1');
      expect(kMerchantCgvCheckboxText,
          "J'ai lu et j'accepte les conditions générales de vente PROXIPLAY (version 2.1, applicables à compter du 1er décembre 2026).");
      expect(kMerchantCgvUrl,
          'https://www.proxiplay.fr/legal-content/sections/CGV.pdf');
      expect(kMerchantCgvCheckboxText.contains(kMerchantCgvLinkText), isTrue);
    });
  });

  group('MerchantCgvCheckbox', () {
    Future<List<Uri>> pumpBox(WidgetTester tester, ValueNotifier<bool> value) async {
      final opened = <Uri>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: value,
            builder: (_, current, __) => MerchantCgvCheckbox(
              value: current,
              onChanged: (next) => value.value = next,
              openUrl: (uri) async {
                opened.add(uri);
                return true;
              },
            ),
          ),
        ),
      ));
      return opened;
    }

    testWidgets('affiche le texte exact, case non cochée', (tester) async {
      final value = ValueNotifier(false);
      await pumpBox(tester, value);
      final text = tester.widget<Text>(find.byKey(const ValueKey('merchant_cgv_text')));
      expect(text.textSpan!.toPlainText(), kMerchantCgvCheckboxText);
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
    });

    testWidgets('le lien s\'ouvre par simple appui, sans cocher la case', (tester) async {
      final value = ValueNotifier(false);
      final opened = await pumpBox(tester, value);
      await tester.tapOnText(find.textRange.ofSubstring(kMerchantCgvLinkText));
      await tester.pump();
      expect(opened, [Uri.parse(kMerchantCgvUrl)]);
      expect(value.value, isFalse);
    });

    testWidgets('la case et le reste du texte cochent / décochent', (tester) async {
      final value = ValueNotifier(false);
      final opened = await pumpBox(tester, value);
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      expect(value.value, isTrue);
      await tester.tapOnText(find.textRange.ofSubstring('PROXIPLAY (version 2.1'));
      await tester.pump();
      expect(value.value, isFalse);
      expect(opened, isEmpty);
    });

    testWidgets('le TapGestureRecognizer est libéré au démontage', (tester) async {
      final value = ValueNotifier(false);
      await pumpBox(tester, value);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });
  });

  group('MerchantLegalTermsCheckbox', () {
    Future<List<String>> pumpLegal(WidgetTester tester, ValueNotifier<bool> value) async {
      final opened = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: value,
            builder: (_, current, __) => MerchantLegalTermsCheckbox(
              value: current,
              onChanged: (next) => value.value = next,
              onOpenLegal: () => opened.add('legal'),
            ),
          ),
        ),
      ));
      return opened;
    }

    testWidgets('texte exact (CGU et politique de confidentialité), case non cochée', (tester) async {
      final value = ValueNotifier(false);
      await pumpLegal(tester, value);
      final text = tester.widget<Text>(find.byKey(const ValueKey('merchant_legal_terms_text')));
      expect(text.textSpan!.toPlainText(), kMerchantLegalTermsText);
      expect(kMerchantLegalTermsText,
          "En cochant la case, vous acceptez nos conditions générales d'utilisation ainsi que notre politique de confidentialité.");
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
    });

    testWidgets('chaque lien ouvre LegalPage par simple appui, sans cocher la case', (tester) async {
      final value = ValueNotifier(false);
      final opened = await pumpLegal(tester, value);
      await tester.tapOnText(find.textRange.ofSubstring(kMerchantCguLinkText));
      await tester.pump();
      await tester.tapOnText(find.textRange.ofSubstring(kMerchantPrivacyLinkText));
      await tester.pump();
      expect(opened, ['legal', 'legal']);
      expect(value.value, isFalse);
    });

    testWidgets('la case et le reste du texte cochent / décochent', (tester) async {
      final value = ValueNotifier(false);
      final opened = await pumpLegal(tester, value);
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      expect(value.value, isTrue);
      await tester.tapOnText(find.textRange.ofSubstring('En cochant la case'));
      await tester.pump();
      expect(value.value, isFalse);
      expect(opened, isEmpty);
    });

    testWidgets('les TapGestureRecognizer sont libérés au démontage', (tester) async {
      final value = ValueNotifier(false);
      await pumpLegal(tester, value);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });
  });

  group('parseMerchantCgvStatus', () {
    test('ouvert seulement avec gateEnabled == true et une version', () {
      final open = parseMerchantCgvStatus({'gateEnabled': true, 'currentVersion': '2.1'});
      expect(open.gateEnabled, isTrue);
      expect(open.currentVersion, '2.1');
    });

    test('toute autre réponse : fermé', () {
      for (final data in <Object?>[
        null,
        'x',
        <String, dynamic>{},
        {'gateEnabled': false, 'currentVersion': '2.1'},
        {'gateEnabled': 'true', 'currentVersion': '2.1'},
        {'gateEnabled': true, 'currentVersion': ''},
        {'gateEnabled': true, 'currentVersion': 21},
      ]) {
        expect(parseMerchantCgvStatus(data).gateEnabled, isFalse, reason: '$data');
      }
    });
  });

  group('classifyMerchantCgvError', () {
    FirebaseFunctionsException fx(String code, [Object? details]) =>
        FirebaseFunctionsException(code: code, message: code, details: details);

    test('fonction indisponible', () {
      expect(classifyMerchantCgvError(fx('not-found')), MerchantCgvErrorKind.unavailable);
      expect(classifyMerchantCgvError(fx('unimplemented')), MerchantCgvErrorKind.unavailable);
      expect(classifyMerchantCgvError(fx('failed-precondition', {'reason': 'cgv_config_unavailable'})),
          MerchantCgvErrorKind.unavailable);
    });

    test('accès refusé', () {
      expect(classifyMerchantCgvError(fx('permission-denied')), MerchantCgvErrorKind.denied);
      expect(classifyMerchantCgvError(fx('unauthenticated')), MerchantCgvErrorKind.denied);
    });

    test('réseau', () {
      expect(classifyMerchantCgvError(fx('unavailable')), MerchantCgvErrorKind.network);
      expect(classifyMerchantCgvError(fx('deadline-exceeded')), MerchantCgvErrorKind.network);
      expect(classifyMerchantCgvError(Exception('socket')), MerchantCgvErrorKind.network);
    });

    test('version des CGV différente : mise à jour de l\'app', () {
      expect(
          classifyMerchantCgvError(
              fx('failed-precondition', {'reason': 'cgv_version_mismatch', 'currentVersion': '2.2'})),
          MerchantCgvErrorKind.outdatedApp);
    });

    test('autres cas', () {
      expect(classifyMerchantCgvError(fx('internal')), MerchantCgvErrorKind.unknown);
      expect(classifyMerchantCgvError(StateError('cgv_not_confirmed')), MerchantCgvErrorKind.unknown);
    });

    test('un message distinct par cause', () {
      final messages = MerchantCgvErrorKind.values.map(merchantCgvErrorMessage).toSet();
      expect(messages.length, MerchantCgvErrorKind.values.length);
    });
  });

  group('applyMerchantCgvRequirement', () {
    AuthenticatedHomeTarget apply(
      AuthenticatedHomeTarget target,
      Roles? role,
      String? accepted, {
      bool gateEnabled = true,
      String? current = '2.1',
    }) =>
        applyMerchantCgvRequirement(
          target: target,
          effectiveRole: role,
          cgvAcceptedVersion: accepted,
          gateEnabled: gateEnabled,
          currentVersion: current,
        );

    const gatedTargets = [
      AuthenticatedHomeTarget.commercantHome,
      AuthenticatedHomeTarget.waitingValidation,
      AuthenticatedHomeTarget.rejected,
    ];

    test('écran ouvert, commerçant sans acceptation : écran CGV, prioritaire', () {
      for (final target in gatedTargets) {
        expect(apply(target, Roles.commercant, null), AuthenticatedHomeTarget.merchantCgvRequired);
        expect(apply(target, Roles.commercant, ''), AuthenticatedHomeTarget.merchantCgvRequired);
        expect(apply(target, Roles.commercant, '  '), AuthenticatedHomeTarget.merchantCgvRequired);
      }
    });

    test('écran ouvert : une autre version que celle en vigueur ne suffit pas', () {
      for (final target in gatedTargets) {
        expect(apply(target, Roles.commercant, '2.0'), AuthenticatedHomeTarget.merchantCgvRequired);
        expect(apply(target, Roles.commercant, '2.1', current: '2.2'),
            AuthenticatedHomeTarget.merchantCgvRequired);
      }
    });

    test('écran ouvert, version en vigueur acceptée : routage habituel', () {
      for (final target in gatedTargets) {
        expect(apply(target, Roles.commercant, '2.1'), target);
        expect(apply(target, Roles.commercant, ' 2.1 ', current: '2.1 '), target);
      }
    });

    test('écran fermé ou version en vigueur inconnue : aucun effet', () {
      for (final target in gatedTargets) {
        expect(apply(target, Roles.commercant, null, gateEnabled: false), target);
        expect(apply(target, Roles.commercant, null, current: null), target);
        expect(apply(target, Roles.commercant, null, current: ''), target);
      }
    });

    test('joueur et admin : aucun effet', () {
      expect(apply(AuthenticatedHomeTarget.joueurHome, Roles.joueur, null), AuthenticatedHomeTarget.joueurHome);
      expect(apply(AuthenticatedHomeTarget.rejected, Roles.joueur, null), AuthenticatedHomeTarget.rejected);
      expect(apply(AuthenticatedHomeTarget.adminHome, Roles.admin, null), AuthenticatedHomeTarget.adminHome);
    });

    test('conflit de rôle, fiche absente, profil à compléter : inchangé', () {
      expect(apply(AuthenticatedHomeTarget.routingIssue, Roles.commercant, null), AuthenticatedHomeTarget.routingIssue);
      expect(apply(AuthenticatedHomeTarget.pendingInfo, Roles.commercant, null), AuthenticatedHomeTarget.pendingInfo);
    });

    test('merchantCgvRequirementMayApply : commerçant et cibles concernées seulement', () {
      for (final target in AuthenticatedHomeTarget.values) {
        expect(merchantCgvRequirementMayApply(target: target, effectiveRole: Roles.commercant),
            gatedTargets.contains(target), reason: '$target');
        expect(merchantCgvRequirementMayApply(target: target, effectiveRole: Roles.joueur), isFalse);
        expect(merchantCgvRequirementMayApply(target: target, effectiveRole: null), isFalse);
      }
    });

    test('enchaîné avec resolveTargetFromResolvedRole', () {
      AuthenticatedHomeTarget resolve(AccountStatus? status, String? version, {bool gate = true}) => apply(
            resolveTargetFromResolvedRole(
              documentExists: true,
              effectiveRole: Roles.commercant,
              playerSignals: const [],
              accountStatus: status,
            ),
            Roles.commercant,
            version,
            gateEnabled: gate,
          );
      expect(resolve(AccountStatus.pendingValidation, null), AuthenticatedHomeTarget.merchantCgvRequired);
      expect(resolve(AccountStatus.pendingValidation, '2.1'), AuthenticatedHomeTarget.waitingValidation);
      expect(resolve(null, '2.1'), AuthenticatedHomeTarget.commercantHome);
      expect(resolve(null, null, gate: false), AuthenticatedHomeTarget.commercantHome);
    });
  });
}
