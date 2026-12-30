/// 跟读用的朗读文本：把教材词条里的备选写法、注释和符号整理成一句能读的英文。
///
/// 服务端 server/app/services/speak_text.py 有同一套规则，改这里要同步改那边。
library;

const _charMap = <String, String>{
  '’': "'",
  '‘': "'",
  '‑': '-',
  '‐': '-',
  '\u00a0': ' ',
  '“': ' ',
  '”': ' ',
  '"': ' ',
  '《': ' ',
  '》': ' ',
  '→': ' ',
  '—': ' ',
  '–': ' ',
  '（': '(',
  '）': ')',
  '／': '/',
  '＝': '=',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'á': 'a',
  'à': 'a',
  'í': 'i',
  'ó': 'o',
  'ú': 'u',
  'ü': 'u',
  'ö': 'o',
  'ñ': 'n',
  'ç': 'c',
};

const _wordPattern = r"[A-Za-z0-9][A-Za-z0-9'\-]*";
final _wordRe = RegExp(_wordPattern);
final _altRe = RegExp('^($_wordPattern)([.!?,;:]*)(.*)\$', dotAll: true);
final _abbrEnd = RegExp(r'(?:^|\s)(?:sb|sth|Mr|Mrs|Ms|Dr|a\.m|p\.m|P\.E)\.$');
final _abbr = RegExp(r'\b(?:sb|sth|Mr|Mrs|Ms|Dr|a\.m|p\.m|P\.E)\.');
final _endPunct = RegExp(r'[.!?]$');
final _alnum = RegExp(r'[A-Za-z0-9]');
const _keepInner = {'of', 'to', 'in', 'on', 'at', 'for', 'with', 'be'};
const _phraseHeads = {
  'take',
  'put',
  'keep',
  'give',
  'make',
  'set',
  'be',
  'lots',
  'would',
  'such',
  'of',
  'doing',
  'get',
  'have',
};

String _squash(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

List<String> _words(String text) => [
  for (final m in _wordRe.allMatches(text)) m[0]!.toLowerCase(),
];

String _stripParentheses(String text) {
  return _squash(
    text.replaceAllMapped(RegExp(r'\(([^()]*)\)'), (m) {
      final inner = m[1]!.trim();
      final before = text.substring(0, m.start).trim();
      final after = text.substring(m.end).trim();
      if (inner.startsWith('=')) return ' ';
      if (before.isEmpty ||
          _alnum.hasMatch(after) ||
          _keepInner.contains(inner.toLowerCase())) {
        return ' $inner ';
      }
      return ' ';
    }),
  );
}

String _resolveOneSlash(String text) {
  final idx = text.indexOf('/');
  final left = text.substring(0, idx).trim();
  final right = text.substring(idx + 1).trim();
  if (left.isEmpty) return right;
  final nextSlash = right.indexOf('/');
  final alt = nextSlash < 0 ? right : right.substring(0, nextSlash);
  final tail = nextSlash < 0 ? '' : right.substring(nextSlash);
  final lw = _words(left);
  final rw = _words(alt);
  if (rw.isEmpty) return left + tail;
  if (lw.isEmpty) return right;

  if (_endPunct.hasMatch(left) && !_abbrEnd.hasMatch(left)) return left;
  if (RegExp(r'^(?:Yes|No|Sure|Sorry)\b').hasMatch(alt) && lw.length > 1) {
    return left;
  }

  final m = _altRe.firstMatch(alt);
  if (m == null) return '$left $right';
  final punct = m[2]!;
  final remainder = m[3]!;

  final body = text.replaceAll(_abbr, '').trim();
  final sentence = _endPunct.hasMatch(body) && lw.length + rw.length > 4;
  if (!sentence && rw.length > 1) {
    final shared = lw.toSet().intersection(rw.toSet())
      ..removeAll(const ['sb', 'sth']);
    final bool whole;
    if (lw.length == 1) {
      whole = rw.first == 'the';
    } else {
      whole =
          shared.isNotEmpty ||
          _phraseHeads.contains(rw.first) ||
          (rw.first == 'to' && lw.last.endsWith('ing'));
    }
    if (whole) return left + tail;
  }
  return left + punct + remainder + tail;
}

String _resolveSlashes(String input) {
  var text = input.replaceAllMapped(
    RegExp(r'(\d)/(\d)'),
    (m) => '${m[1]}\u0001${m[2]}',
  );
  for (var i = 0; i < 10 && text.contains('/'); i++) {
    text = _squash(_resolveOneSlash(text));
  }
  return text.replaceAll('\u0001', '/');
}

String speakableText(String raw) {
  final original = _squash(raw);
  if (original.isEmpty) return original;
  final mapped = StringBuffer();
  for (final rune in original.runes) {
    final ch = String.fromCharCode(rune);
    mapped.write(_charMap[ch] ?? ch);
  }
  var text = mapped.toString().replaceAll(RegExp(r'-{2,}'), ' ');
  text = _stripParentheses(_squash(text));
  if (text.contains('=')) {
    final head = text.split('=').first.trim();
    if (head.isNotEmpty) text = head;
  }
  text = text.replaceAll(RegExp(r'(?:…|\.{2,})+\.?\s*ing\b'), ' ');
  text = text.replaceAll(RegExp(r'(?:…|\.{2,})+\.?'), ' ');
  text = _squash(text.replaceAll('+', ' '));
  if (text.contains('/')) text = _resolveSlashes(text);
  text = text.replaceAllMapped(
    RegExp(r'([,!?;:])(?=[A-Za-z])'),
    (m) => '${m[1]} ',
  );
  text = text.replaceAllMapped(
    RegExp(r'([A-Za-z][a-z])\.(?=[A-Z])'),
    (m) => '${m[1]}. ',
  );
  text = text.replaceAllMapped(
    RegExp(r'\b(sb|sth)\.(?=[a-z])'),
    (m) => '${m[1]}. ',
  );
  text = text.replaceAllMapped(RegExp(r'\s+([,.!?;:])'), (m) => m[1]!);
  text = _squash(text).replaceAll(RegExp(r'^[ ,;:\-]+|[ ,;:\-]+$'), '');
  if (!_alnum.hasMatch(text)) return original;
  return text;
}
