/// UI 数量展示：避免大数字把并排文案撑变形。
String formatCount(int value) {
  if (value < 1000) return '$value';
  if (value < 10000) {
    final k = value / 1000;
    final text = k == k.roundToDouble()
        ? '${k.toInt()}k'
        : '${k.toStringAsFixed(1)}k';
    return text;
  }
  if (value < 100000) {
    final w = value / 10000;
    final text = w == w.roundToDouble()
        ? '${w.toInt()}万'
        : '${w.toStringAsFixed(1)}万';
    return text;
  }
  return '10万+';
}
