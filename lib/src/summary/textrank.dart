import '../sim/bm25.dart';

/// Sentence-level TextRank (Mihalcea & Tarau, 2004) with BM25 edge weights.
/// Matches snownlp's `summary.textrank.TextRank`.
class TextRank {
  TextRank(this.docs, {this.d = 0.85, this.maxIter = 200, this.minDiff = 0.001}) {
    bm25 = BM25(docs);
    D = docs.length;
    weight = <List<double>>[];
    weightSum = <double>[];
    vertex = List<double>.filled(D, 1.0);
  }

  final List<List<String>> docs;
  late final BM25 bm25;
  late int D;
  late List<List<double>> weight;
  late List<double> weightSum;
  late List<double> vertex;
  double d;
  int maxIter;
  double minDiff;
  List<(int, double)> top = const [];

  void solve() {
    for (var cnt = 0; cnt < D; cnt++) {
      final scores = bm25.simall(docs[cnt]);
      weight.add(scores);
      weightSum.add(_sum(scores) - scores[cnt]);
    }
    for (var iter = 0; iter < maxIter; iter++) {
      final m = List<double>.filled(D, 0.0);
      var maxDiff = 0.0;
      for (var i = 0; i < D; i++) {
        var s = 1 - d;
        for (var j = 0; j < D; j++) {
          if (j == i || weightSum[j] == 0) continue;
          s += d * weight[j][i] / weightSum[j] * vertex[j];
        }
        m[i] = s;
        final diff = (s - vertex[i]).abs();
        if (diff > maxDiff) maxDiff = diff;
      }
      vertex = m;
      if (maxDiff <= minDiff) break;
    }
    top = [for (var i = 0; i < D; i++) (i, vertex[i])]
      ..sort((a, b) => b.$2.compareTo(a.$2));
  }

  /// Top `limit` document indices, sorted by TextRank score (desc).
  List<int> topIndex(int limit) => top.take(limit).map((e) => e.$1).toList();

  /// Top `limit` documents (whole lists), sorted by TextRank score (desc).
  List<List<String>> topDocs(int limit) =>
      top.take(limit).map((e) => docs[e.$1]).toList();

  static double _sum(List<double> xs) =>
      xs.fold<double>(0, (a, b) => a + b);
}

/// Keyword TextRank: window-5 co-occurrence graph over words.
/// Matches snownlp's `summary.textrank.KeywordTextRank`.
class KeywordTextRank {
  KeywordTextRank(this.docs,
      {this.d = 0.85, this.maxIter = 200, this.minDiff = 0.001}) {
    words = <String, Set<String>>{};
    vertex = <String, double>{};
  }

  final List<List<String>> docs;
  late Map<String, Set<String>> words;
  late Map<String, double> vertex;
  double d;
  int maxIter;
  double minDiff;
  List<(String, double)> top = const [];

  void solve() {
    for (final doc in docs) {
      for (var i = 0; i < doc.length; i++) {
        final word = doc[i];
        words.putIfAbsent(word, () => <String>{});
        vertex.putIfAbsent(word, () => 1.0);
        // Window of 5: link the new word with the up-to-4 preceding words.
        // Adding both directions once here is equivalent to the reference's
        // nested queue loops, which re-added the same pairs repeatedly.
        final start = i > 4 ? i - 4 : 0;
        for (var j = start; j < i; j++) {
          final other = doc[j];
          if (other == word) continue;
          words[word]!.add(other);
          words[other]!.add(word);
        }
      }
    }
    for (var iter = 0; iter < maxIter; iter++) {
      final m = <String, double>{};
      var maxDiff = 0.0;
      // Preserve the reference's accumulation order (score / neighbour count,
      // ascending) because it affects the last bits of the floating-point
      // sums. The ratio is computed once per word instead of twice per sort
      // comparison.
      final ordered = <(double, MapEntry<String, double>)>[];
      for (final entry in vertex.entries) {
        final neighbours = words[entry.key]!.length;
        if (neighbours == 0) continue;
        ordered.add((entry.value / neighbours, entry));
      }
      ordered.sort((a, b) => a.$1.compareTo(b.$1));
      for (final item in ordered) {
        final k = item.$2.key;
        final neighbours = words[k]!;
        final share = d / neighbours.length * item.$2.value;
        for (final j in neighbours) {
          if (k == j) continue;
          final prev = m[j];
          m[j] = (prev ?? (1 - d)) + share;
        }
      }
      for (final k in vertex.keys) {
        final previous = vertex[k]!;
        final updated = m[k];
        if (updated != null) {
          final diff = (updated - previous).abs();
          if (diff > maxDiff) maxDiff = diff;
        }
      }
      vertex = m;
      if (maxDiff <= minDiff) break;
    }
    top = [for (final e in vertex.entries) (e.key, e.value)]
      ..sort((a, b) => b.$2.compareTo(a.$2));
  }

  /// Top `limit` keywords (just the strings), sorted by score (desc).
  List<String> topIndex(int limit) => top.take(limit).map((e) => e.$1).toList();
}