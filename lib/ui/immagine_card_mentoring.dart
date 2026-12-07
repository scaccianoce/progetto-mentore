import 'package:flutter/material.dart';

const immaginiCardMentoring = <String>[
  'assets/card/mentoring-campus.png',
  'assets/card/mentoring-workshop.png',
  'assets/card/mentoring-community.png',
];

class ImmagineCardMentoring extends StatelessWidget {
  const ImmagineCardMentoring({super.key, this.url, required this.indice});

  final String? url;
  final int indice;

  @override
  Widget build(BuildContext context) {
    final immagineUrl = url?.trim() ?? '';
    final immagine = immagineUrl.isEmpty
        ? Image.asset(
            immaginiCardMentoring[indice % immaginiCardMentoring.length],
            fit: BoxFit.cover,
          )
        : Image.network(
            immagineUrl,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Image.asset(
              immaginiCardMentoring[indice % immaginiCardMentoring.length],
              fit: BoxFit.cover,
            ),
          );

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: AspectRatio(aspectRatio: 2 / 3, child: immagine),
    );
  }
}
