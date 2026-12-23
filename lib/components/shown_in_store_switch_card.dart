import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import '/backend/backend.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/utils/game_shown_in_store.dart';

/// Interrupteur commerçant « Jeu affiché en boutique » (1.1.5, point 20).
/// Écrit par le serveur (setGameShownInStore) ; en cas d'échec, l'interrupteur
/// revient à sa valeur précédente.
class ShownInStoreSwitchCard extends StatefulWidget {
  const ShownInStoreSwitchCard({super.key, required this.game, this.save});

  final GamesRecord game;

  /// Remplaçable dans les tests ; par défaut la fonction serveur.
  final Future<void> Function(String gameId, bool shown)? save;

  @override
  State<ShownInStoreSwitchCard> createState() => _ShownInStoreSwitchCardState();
}

Future<void> _saveWithFunction(String gameId, bool shown) async {
  await FirebaseFunctions.instance
      .httpsCallable('setGameShownInStore')
      .call({'gameId': gameId, 'shown': shown});
}

class _ShownInStoreSwitchCardState extends State<ShownInStoreSwitchCard> {
  late bool _shown = widget.game.shownInStore;
  bool _saving = false;

  Future<void> _toggle(bool value) async {
    final previous = _shown;
    setState(() {
      _shown = value;
      _saving = true;
    });
    try {
      await (widget.save ?? _saveWithFunction)(widget.game.reference.id, value);
    } catch (_) {
      if (!mounted) return;
      setState(() => _shown = previous);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Enregistrement impossible. Réessayez.')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    return Container(
      key: const ValueKey('shown-in-store-switch-card'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 6.0),
      decoration: BoxDecoration(
        color: theme.secondaryBackground,
        borderRadius: BorderRadius.circular(16.0),
      ),
      child: SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        value: _shown,
        onChanged: _saving ? null : _toggle,
        activeColor: const Color(0xFF2F2B79),
        title: const Text(kShownInStoreSwitchLabel,
            style: TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(_shown ? 'Oui' : 'Non'),
      ),
    );
  }
}
