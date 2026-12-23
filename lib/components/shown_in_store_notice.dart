import 'package:flutter/material.dart';

import '/utils/game_shown_in_store.dart';

/// Encart joueur : « Ce jeu est affiché en boutique… » (1.1.5, point 20).
class ShownInStoreNotice extends StatelessWidget {
  const ShownInStoreNotice({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('shown-in-store-notice'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12.0),
      padding: const EdgeInsets.all(14.0),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF5EC),
        borderRadius: BorderRadius.circular(14.0),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.storefront_rounded, color: Color(0xFF1D8348)),
          SizedBox(width: 10.0),
          Expanded(
            child: Text(
              kShownInStorePlayerNotice,
              style: TextStyle(color: Color(0xFF1B4D2B), height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}
