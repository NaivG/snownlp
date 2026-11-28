import 'dart:math' as math;

/// Splits [text] into Unicode code points.
///
/// `String.split('')` would split UTF-16 surrogate pairs in half and count
/// an astral character (e.g. an emoji) as two tokens.
List<String> _codePoints(String text) => [
  for (final rune in text.runes) String.fromCharCode(rune),
];

/// Normalises a BM25 query to a token list. Python accepts either a string
/// (iterated by code point) or a sequence of tokens.
List<String> _tokens(Object doc) =>
    doc is String ? _codePoints(doc) : (doc as List).cast<String>();

/// BM25 (Robertson, Walker, et al.) — used by snownlp's TextRank to build
/// sentence-similarity edges. Defaults match snownlp: `k1 = 1.5`, `b = 0.75`.
class BM25 {
  /// Build an index from [docsOrString].
  ///
  /// * A [String] is treated exactly like Python's `BM25(doc)`: each
  ///   character becomes its own one-token document. snownlp's
  ///   `SnowNLP.__init__` passes the raw document string, so its `tf`,
  ///   `idf`, and `sim` all operate on characters.
  /// * A `List<List<String>>` is a pre-tokenised corpus.
  /// * A `List<String>` is a corpus of strings; each string is split into
  ///   characters, as Python would do when iterating it.
  BM25(Object docsOrString, {this.k1 = 1.5, this.b = 0.75}) {
    final List<List<String>> docs;
    if (docsOrString is String) {
      docs = [
        for (final char in _codePoints(docsOrString)) [char],
      ];
    } else if (docsOrString is List<List<String>>) {
      docs = docsOrString;
    } else {
      docs = [
        for (final doc in docsOrString as List)
          if (doc is String)
            [for (final char in _codePoints(doc)) char]
          else
            (doc as List).cast<String>(),
      ];
    }
    this.docs = docs;
    final n = docs.length;
    if (n == 0) {
      avgdl = 0;
      return;
    }
    D = n;
    avgdl = docs.fold<num>(0, (a, d) => a + d.length) / n;
    for (final doc in docs) {
      final tf = <String, int>{};
      for (final word in doc) {
        tf[word] = (tf[word] ?? 0) + 1;
      }
      f.add(tf);
      for (final entry in tf.entries) {
        df[entry.key] = (df[entry.key] ?? 0) + 1;
      }
    }
    for (final entry in df.entries) {
      // log((N - df + 0.5) / (df + 0.5))  — snownlp's exact formula.
      idf[entry.key] =
          math.log(D - entry.value + 0.5) - math.log(entry.value + 0.5);
    }
  }

  List<List<String>> docs = <List<String>>[];
  int D = 0;
  double avgdl = 0;
  List<Map<String, int>> f = <Map<String, int>>[];
  Map<String, int> df = <String, int>{};
  Map<String, double> idf = <String, double>{};
  double k1;
  double b;

  /// BM25 score of [doc] against the `index`-th document in the corpus.
  ///
  /// [doc] may be a [String] (iterated by code point, like Python) or a
  /// pre-tokenised `List<String>`.
  double sim(Object doc, int index) {
    final words = _tokens(doc);
    final fI = f[index];
    final dlen = docs[index].length;
    var score = 0.0;
    for (final word in words) {
      final c = fI[word];
      if (c == null || c == 0) continue;
      final w = idf[word] ?? 0;
      score += w * c * (k1 + 1) / (c + k1 * (1 - b + b * dlen / avgdl));
    }
    return score;
  }

  /// BM25 score of [doc] against every document in the corpus.
  ///
  /// For an index built from a string there is one corpus document per
  /// character, so the result has one score per character of that string.
  List<double> simall(Object doc) {
    final words = _tokens(doc);
    return [for (var i = 0; i < D; i++) sim(words, i)];
  }
}
