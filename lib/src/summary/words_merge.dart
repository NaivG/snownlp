/// Number of (possibly overlapping) occurrences of [needle] in [haystack].
/// `indexOf` lets the VM scan in native code instead of allocating a
/// `substring` for every candidate position.
int _countOccurrences(String haystack, String needle) {
  if (needle.isEmpty) return 0;
  var count = 0;
  var start = 0;
  while (true) {
    final i = haystack.indexOf(needle, start);
    if (i < 0) return count;
    count++;
    start = i + 1;
  }
}

/// Bigram-frequency merger. When two keywords frequently co-occur
/// adjacent in `doc`, they are concatenated into a single keyword.
/// Mirrors `snownlp.summary.words_merge.SimpleMerge`.
class SimpleMerge {
  SimpleMerge(this.doc, this.words);

  /// Original document string used to count bigram frequencies.
  final String doc;

  /// Candidate keywords from `KeywordTextRank`.
  final List<String> words;

  List<String> merge() {
    final trans = <String, String>{};
    for (final w in words) {
      trans[w] = '';
    }
    for (final w1 in words) {
      final cw = _countOccurrences(doc, w1);
      for (final w2 in words) {
        final cnt = _countOccurrences(doc, w1 + w2);
        if (cw < cnt * 2) {
          trans[w1] = w2;
          break;
        }
      }
    }
    final ret = <String>[];
    for (final w in words) {
      if (!trans.containsKey(w)) continue;
      var s = '';
      var now = trans[w]!;
      // Walk the chain until it terminates.
      // (snownlp deletes from trans as it walks to avoid cycles.)
      while (now.isNotEmpty) {
        s += now;
        if (!trans.containsKey(now)) break;
        final tmp = trans[now]!;
        trans.remove(now);
        now = tmp;
      }
      trans[w] = s;
    }
    for (final w in words) {
      if (trans.containsKey(w)) ret.add(w + trans[w]!);
    }
    return ret;
  }
}