import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

typedef WordTapCallback = void Function(String word);

/// 英文文本按单词可点；标点不可点。
class WordTapText extends StatefulWidget {
  const WordTapText({
    super.key,
    required this.text,
    required this.onWordTap,
    this.style,
  });

  final String text;
  final WordTapCallback onWordTap;
  final TextStyle? style;

  @override
  State<WordTapText> createState() => _WordTapTextState();
}

class _WordTapTextState extends State<WordTapText> {
  static final _tokenPattern = RegExp(r"[A-Za-z]+(?:'[A-Za-z]+)?|[^A-Za-z]+");
  static final _wordPattern = RegExp(r"^[A-Za-z]+(?:'[A-Za-z]+)?$");

  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant WordTapText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      for (final r in _recognizers) {
        r.dispose();
      }
      _recognizers.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.style ??
        const TextStyle(
          height: 1.45,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: AppTheme.ink,
        );

    final spans = <InlineSpan>[];
    var recogIndex = 0;

    for (final match in _tokenPattern.allMatches(widget.text)) {
      final token = match.group(0)!;
      final isWord = _wordPattern.hasMatch(token);
      if (isWord) {
        TapGestureRecognizer recognizer;
        if (recogIndex < _recognizers.length) {
          recognizer = _recognizers[recogIndex];
          recognizer.onTap = () => widget.onWordTap(token);
        } else {
          recognizer = TapGestureRecognizer()
            ..onTap = () => widget.onWordTap(token);
          _recognizers.add(recognizer);
        }
        recogIndex++;
        spans.add(
          TextSpan(
            text: token,
            style: base,
            recognizer: recognizer,
          ),
        );
      } else {
        spans.add(TextSpan(text: token, style: base));
      }
    }

    // 多余 recognizer 清理（文本变短时）
    if (recogIndex < _recognizers.length) {
      for (var i = recogIndex; i < _recognizers.length; i++) {
        _recognizers[i].dispose();
      }
      _recognizers.removeRange(recogIndex, _recognizers.length);
    }

    return Text.rich(TextSpan(children: spans));
  }
}
