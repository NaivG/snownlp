import 'dart:math' as math;
import 'dart:typed_data';

import '../config.dart';
import '../utils/binary_format.dart';
import '../utils/frequency.dart';

/// Xue & Shen (2003) character-based generative model for Chinese word
/// segmentation. Uses BMES tags (begin / middle / end / single) and a
/// 3-gram interpolated probability table.
///
/// Inherits the same schema as the snownlp `seg.marshal.3` payload.
class CharacterBasedGenerativeModel {
  CharacterBasedGenerativeModel();

  double l1 = 0.0;
  double l2 = 0.0;
  double l3 = 0.0;
  List<String> status = const ['b', 'm', 'e', 's'];
  NormalProb uni = NormalProb();
  NormalProb bi = NormalProb();
  NormalProb tri = NormalProb();

  /// Serialized key of the padding token `('', 'BOS')`.
  ///
  /// snownlp seeds its decoder with two of these, so a transition from the
  /// initial state uses both components. The empty word is part of the key
  /// (`\x01BOS`), not just `BOS`.
  static const String _bosKey = '\x01BOS';

  static double _div(num v1, num v2) => v2 == 0 ? 0 : v1.toDouble() / v2.toDouble();

  /// Run the viterbi-style decoder on a sentence (a list of characters).
  /// Returns the BMES tag for each character.
  ///
  /// The decoder keeps at most `status.length²` live states (16 for BMES).
  /// Instead of copying each partial path on every transition, it stores one
  /// back-pointer per state and rebuilds the winning path once at the end.
  /// The per-step transition tables (unigram / bigram / trigram counts) are
  /// also hoisted out of the inner loop so each key is looked up only once.
  List<String> tag(List<String> data) {
    final n = data.length;
    if (n == 0) return const [];
    final tags = status;
    final tagCount = tags.length;
    if (tagCount == 0) return List.filled(n, 'n');
    final stateCount = tagCount * tagCount;
    final total = uni.total.toDouble();
    final uniNone = uni.none;

    // Unigram buckets for the current character. A character is "known" when
    // at least one of its (char, tag) unigram counts is non-zero.
    List<String> keysFor(String w) =>
        [for (var k = 0; k < tagCount; k++) '$w\x01${tags[k]}'];
    var keys = keysFor(data[0]);
    var unigrams = [for (final key in keys) uni.d[key] ?? uniNone];
    var notFound = total == 0 || !unigrams.any((c) => c != 0);

    // State layout after character 0: slot == tag index. The first component
    // of a state key is the second `('', 'BOS')` pair for this step, matching
    // snownlp's two-element initial state.
    var scores = Float64List(stateCount);
    var order = <int>[];
    for (var k = 0; k < tagCount; k++) {
      scores[k] = notFound
          ? 0.0
          : _logProbCounts(_bosKey, _bosKey, keys[k]);
      order.add(k);
    }

    final backs = <Int32List>[Int32List(0)];
    var prevKeys = keys;
    var prevPrevKeys = const <String>[];
    var prevUnigrams = unigrams;

    for (var t = 1; t < n; t++) {
      keys = keysFor(data[t]);
      unigrams = [for (final key in keys) uni.d[key] ?? uniNone];
      notFound = total == 0 || !unigrams.any((c) => c != 0);

      // Transition tables, indexed by [tag_{t-2}][tag_{t-1}][tag_t].
      // They are only needed when the current character is known.
      final denBi = Float64List(stateCount); // P(pair_{t-1} | ...) denominator
      final nextBi = Float64List(stateCount); // bigram(pair_{t-1}, pair_t)
      final triVal = Float64List(stateCount * tagCount);
      if (!notFound) {
        for (var j = 0; j < tagCount; j++) {
          for (var k = 0; k < tagCount; k++) {
            nextBi[j * tagCount + k] =
                (bi.d['${prevKeys[j]}\x01${keys[k]}'] ?? bi.none).toDouble();
          }
        }
        for (var i = 0; i < tagCount; i++) {
          final s1 = t == 1 ? _bosKey : prevPrevKeys[i];
          for (var j = 0; j < tagCount; j++) {
            final denominator =
                (bi.d['$s1\x01${prevKeys[j]}'] ?? bi.none).toDouble();
            denBi[i * tagCount + j] = denominator;
            if (denominator == 0) continue;
            for (var k = 0; k < tagCount; k++) {
              triVal[(i * tagCount + j) * tagCount + k] =
                  (tri.d['$s1\x01${prevKeys[j]}\x01${keys[k]}'] ?? tri.none)
                      .toDouble();
            }
          }
        }
      }

      final nextScores = Float64List(stateCount);
      final nextOrder = <int>[];
      final back = Int32List(stateCount)..fillRange(0, stateCount, -1);

      for (var k = 0; k < tagCount; k++) {
        final uniPart = total == 0 ? 0.0 : l1 * (unigrams[k] / total);
        for (final pre in order) {
          final i = pre ~/ tagCount;
          final j = pre % tagCount;
          double p;
          if (notFound) {
            // snownlp's fast path: no log-prob work, and duplicate keys are
            // overwritten (so the last predecessor wins).
            p = scores[pre];
          } else {
            var biPart = 0.0;
            if (prevUnigrams[j] != 0) {
              biPart = l2 * nextBi[j * tagCount + k] / prevUnigrams[j];
            }
            var triPart = 0.0;
            final denominator = denBi[i * tagCount + j];
            if (denominator != 0) {
              triPart =
                  l3 * triVal[(i * tagCount + j) * tagCount + k] / denominator;
            }
            final sum = uniPart + biPart + triPart;
            p = scores[pre] +
                (sum == 0 ? double.negativeInfinity : math.log(sum));
          }
          final slot = j * tagCount + k;
          if (notFound) {
            if (back[slot] == -1) nextOrder.add(slot);
            nextScores[slot] = p;
            back[slot] = pre;
          } else if (back[slot] == -1) {
            nextOrder.add(slot);
            nextScores[slot] = p;
            back[slot] = pre;
          } else if (p > nextScores[slot]) {
            nextScores[slot] = p;
            back[slot] = pre;
          }
        }
      }

      scores = nextScores;
      order = nextOrder;
      backs.add(back);
      prevPrevKeys = prevKeys;
      prevKeys = keys;
      prevUnigrams = unigrams;
    }

    // Python's `max(now, key=lambda x: x[1])` keeps the FIRST state on ties
    // (and when comparisons are false/NaN); mirror that exactly.
    var bestSlot = order.first;
    var bestScore = scores[bestSlot];
    for (final slot in order) {
      if (scores[slot] > bestScore) {
        bestScore = scores[slot];
        bestSlot = slot;
      }
    }

    final result = List<String>.filled(n, '');
    var slot = bestSlot;
    for (var t = n - 1; t >= 1; t--) {
      result[t] = tags[slot % tagCount];
      slot = backs[t][slot];
    }
    result[0] = tags[slot % tagCount];
    return result;
  }

  /// `_logProb` variant that reads the raw count tables. Semantically
  /// identical to the Python `log_prob`, used for the first character where
  /// no transition tables exist yet.
  double _logProbCounts(String s1, String s2, String s3) {
    final uniTotal = uni.total.toDouble();
    final uniPart = uniTotal == 0
        ? 0.0
        : l1 * ((uni.d[s3] ?? uni.none).toDouble() / uniTotal);
    final biPart = _div(
      l2 * (bi.d['$s2\x01$s3'] ?? bi.none),
      uni.d[s2] ?? uni.none,
    );
    final triPart = _div(
      l3 * (tri.d['$s1\x01$s2\x01$s3'] ?? tri.none),
      bi.d['$s1\x01$s2'] ?? bi.none,
    );
    final sum = uniPart + biPart + triPart;
    if (sum == 0) return double.negativeInfinity;
    return math.log(sum);
  }

  /// Decode a sentence string into BMES tags.
  List<String> seg(String sentence) {
    final chars = sentence.split('');
    final tags = tag(chars);
    final out = <String>[];
    var start = 0;
    for (var i = 0; i < chars.length; i++) {
      final t = tags[i];
      if (t == 'e') {
        out.add(sentence.substring(start, i + 1));
        start = i + 1;
      } else if (t == 'b' || t == 's') {
        if (start < i) out.add(sentence.substring(start, i));
        start = i;
      }
    }
    if (start < chars.length) out.add(sentence.substring(start));
    return out;
  }

  static NormalProb _loadProb(BaseProbData data) {
    final p = NormalProb();
    p.total = data.total;
    p.none = data.none;
    // The decoded map is freshly allocated and never mutated, so it can be
    // adopted directly. Copying it here used to double peak load memory.
    p.d = data.d;
    return p;
  }

  /// Load the model from the `seg.bin` asset.
  static Future<CharacterBasedGenerativeModel> load() async {
    final raw = await SnowConfig.instance.loadModelBytes('seg.bin');
    final gz = BinaryFormat.readPayloadFromBytes(
      raw,
      BinaryFormat.typeSeg,
      source: 'seg.bin',
    );
    final d = BinaryFormat.readSeg(gz);
    final m = CharacterBasedGenerativeModel()
      ..l1 = d.l1
      ..l2 = d.l2
      ..l3 = d.l3
      ..status = d.status
      ..uni = _loadProb(d.uni)
      ..bi = _loadProb(d.bi)
      ..tri = _loadProb(d.tri);
    return m;
  }
}
