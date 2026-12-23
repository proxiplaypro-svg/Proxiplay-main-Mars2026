import 'package:flutter/material.dart';

import '/auth/firebase_auth/auth_util.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/utils/out_of_plays_popup.dart';

/// Popup « À demain ! » (point 12 de la 1.1.5). Renvoie true quand le joueur
/// a coché « Ne plus afficher ce message ».
class OutOfPlaysPopupDialog extends StatefulWidget {
  const OutOfPlaysPopupDialog({super.key});

  @override
  State<OutOfPlaysPopupDialog> createState() => _OutOfPlaysPopupDialogState();
}

class _OutOfPlaysPopupDialogState extends State<OutOfPlaysPopupDialog> {
  bool _dontShowAgain = false;

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    return AlertDialog(
      key: const ValueKey('out-of-plays-popup'),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20.0)),
      title: const Text(
        kOutOfPlaysPopupTitle,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 20.0, fontWeight: FontWeight.w800),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              kOutOfPlaysPopupBody,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15.0, height: 1.4),
            ),
            const SizedBox(height: 12.0),
            CheckboxListTile(
              key: const ValueKey('out-of-plays-popup-opt-out'),
              value: _dontShowAgain,
              onChanged: (value) =>
                  setState(() => _dontShowAgain = value ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              dense: true,
              activeColor: theme.primary,
              title: const Text(kOutOfPlaysPopupOptOut,
                  style: TextStyle(fontSize: 14.0)),
            ),
          ],
        ),
      ),
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(_dontShowAgain),
          style: ElevatedButton.styleFrom(
            backgroundColor: theme.primary,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14.0),
            ),
          ),
          child: const Text(kOutOfPlaysPopupButton),
        ),
      ],
    );
  }
}

/// Présente la popup si le joueur y a droit maintenant (une fois par jour,
/// jamais après « Ne plus afficher »). L'appelant a déjà vérifié qu'il ne
/// reste aucune partie jouable.
Future<void> presentOutOfPlaysPopupIfNeeded(BuildContext context) async {
  // Laisse l'écran s'installer (retour du jeu, autres fenêtres).
  await Future<void>.delayed(const Duration(milliseconds: 800));
  if (!context.mounted) return;
  final isAudience = isOutOfPlaysPopupAudience(
    accountId: currentUserUid,
    isGuestOrAnonymous: isGuestOrAnonymous,
    userRole: currentUserDocument?.userRole?.name,
  );
  // Une autre fenêtre est ouverte : pas comptée comme vue, elle attendra.
  if (!isAudience || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
  final accountId = currentUserUid;
  if (!await takeOutOfPlaysPopup(accountId, DateTime.now()) ||
      !context.mounted) {
    return;
  }
  final dontShowAgain = await showDialog<bool>(
    context: context,
    builder: (_) => const OutOfPlaysPopupDialog(),
  );
  if (dontShowAgain == true) {
    await optOutOfOutOfPlaysPopup(accountId);
  }
}
