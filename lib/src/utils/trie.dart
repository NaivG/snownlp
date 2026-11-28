/// Port of `snownlp/utils/trie.py`. A simple character-keyed trie used by
/// `zh2hans` and `pinyin` to perform longest-match substitution / lookup.
class Trie {
  final Map<String, dynamic> _root = <String, dynamic>{};

  void insert(List<String> key, dynamic value) {
    var now = _root;
    for (final k in key) {
      now.putIfAbsent(k, () => <String, dynamic>{});
      now = now[k] as Map<String, dynamic>;
    }
    now['value'] = value;
  }

  /// Walks the trie from `text[start]` collecting the longest match found.
  /// Returns `null` if no entry starts at `start`.
  ({String matched, dynamic value})? find(String text, [int start = 0]) {
    var node = _root;
    var pos = start;
    var end = -1;
    dynamic value;
    final n = text.length;
    while (pos < n) {
      final child = node[text[pos]];
      if (child is! Map<String, dynamic>) break;
      node = child;
      final v = node['value'];
      if (v != null) {
        end = pos + 1;
        value = v;
      }
      pos++;
    }
    if (end < 0) return null;
    return (matched: text.substring(start, end), value: value);
  }

  /// Translate `text` greedily from left to right. If `withNotFound` is true
  /// (the default), unmatched characters are passed through unchanged.
  List<dynamic> translate(String text, {bool withNotFound = true}) {
    final out = <dynamic>[];
    var pos = 0;
    final n = text.length;
    while (pos < n) {
      final found = find(text, pos);
      if (found != null) {
        out.add(found.value);
        pos += found.matched.length;
        continue;
      }
      if (withNotFound) {
        out.add(text[pos]);
      }
      pos++;
    }
    return out;
  }
}