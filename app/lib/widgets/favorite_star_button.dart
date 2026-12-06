import 'package:flutter/material.dart';

import '../data/demo_word_sets.dart';
import '../data/demo_words.dart';
import '../services/favorite_words_service.dart';
import 'app_toast.dart';

class FavoriteStarButton extends StatelessWidget {
  const FavoriteStarButton({
    super.key,
    required this.word,
    required this.wordSet,
    this.iconSize = 24,
  });

  final DemoWord word;
  final DemoWordSet wordSet;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: FavoriteWordsService.instance,
      builder: (context, _) {
        final fav = FavoriteWordsService.instance.isFavorite(word.en);
        return IconButton(
          tooltip: fav ? '取消收藏' : '收藏',
          onPressed: () async {
            final err = await FavoriteWordsService.instance.toggle(
              word: word,
              wordSet: wordSet,
            );
            if (!context.mounted) return;
            if (err != null) {
              AppToast.show(context, err);
              return;
            }
            AppToast.show(context, fav ? '已取消收藏' : '已收藏');
          },
          icon: Icon(
            fav ? Icons.star_rounded : Icons.star_border_rounded,
            color: fav ? const Color(0xFFF0A85C) : null,
            size: iconSize,
          ),
        );
      },
    );
  }
}
