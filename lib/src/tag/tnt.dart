import 'dart:math' as math;
import 'dart:typed_data';

import '../config.dart';
import '../utils/binary_format.dart';
import '../utils/frequency.dart';

const _sep = '\x01';

typedef _BeamState = ((String, String), double);

/// Brants (2000) TnT statistical POS tagger. Mirrors
/// `snownlp.utils.tnt.TnT`. Uses beam search with `N` candidates and a
/// precomputed `trans` table for the interpolated λ₁·P₁ + λ₂·P₂ + λ₃·P₃
/// log-probability lookup.
class TnT {
  TnT({this.N = 1000});

  int N;
  double l1 = 0.0;
  double l2 = 0.0;
  double l3 = 0.0;
  List<String> status = const [];
  AddOneProb wd = AddOneProb();
  AddOneProb eos = AddOneProb();
  AddOneProb eosd = AddOneProb();
  NormalProb uni = NormalProb();
  NormalProb bi = NormalProb();
  NormalProb tri = NormalProb();
  Map<String, Set<String>> word = <String, Set<String>>{};
  Map<String, double> trans = <String, double>{};

  /// log P(EOS | tag). Returns log(1.0 / |status|) for unknown tags.
  double getEos(String tag) {
    final ed = eosd.get(tag);
    if (!ed.found) {
      return -math.log(status.length.toDouble());
    }
    final e = eos.get('$tag${_sep}EOS');
    return math.log(e.value.toDouble()) - math.log(ed.value.toDouble());
  }

  /// Returns one POS tag per input word.
  List<String> tag(List<String> data) {
    if (data.isEmpty) return const [];

    final tagIndex = <String, int>{
      for (var i = 0; i < status.length; i++) status[i]: i,
    };
    final allTags = status.toSet();
    final eosBonus = <String, double>{
      for (final s in status) s: getEos(s),
    };

    // Per-word metadata for path reconstruction. `tagSteps[t][i]` is the tag
    // of state i after word t; `backSteps[t][i]` is its predecessor's index
    // in the previous word's beam. This replaces copying the whole tag list
    // on every transition with two tiny typed arrays per word.
    final tagSteps = <Uint16List>[];
    final backSteps = <Int32List>[];

    // Beam state: list of (key, score).
    List<_BeamState> now = [(('BOS', 'BOS'), 0.0)];
    for (final w in data) {
      final stage = <(String, String), (double, int)>{};
      final candidates = word[w] ?? allTags;
      for (final s in candidates) {
        final wdScore =
            math.log(wd.get('$s$_sep$w').value.toDouble()) -
                math.log(uni.get(s).value.toDouble());
        for (var preIndex = 0; preIndex < now.length; preIndex++) {
          final pre = now[preIndex];
          final transKey = '${pre.$1.$1}$_sep${pre.$1.$2}$_sep$s';
          final t = trans[transKey];
          if (t == null) continue; // unseen transition
          final p = pre.$2 + wdScore + t;
          final key = (pre.$1.$2, s);
          final existing = stage[key];
          if (existing == null || p > existing.$1) {
            stage[key] = (p, preIndex);
          }
        }
      }
      // Pick top N by score (beam search).
      final sorted = stage.entries
          .map<((String, String), double, int)>(
              (e) => (e.key, e.value.$1, e.value.$2))
          .toList()
        ..sort((a, b) => b.$2.compareTo(a.$2));
      final keep = sorted.length > N ? sorted.sublist(0, N) : sorted;

      final tagsStep = Uint16List(keep.length);
      final backsStep = Int32List(keep.length);
      final nextNow = <_BeamState>[];
      for (var i = 0; i < keep.length; i++) {
        final state = keep[i];
        tagsStep[i] = tagIndex[state.$1.$2]!;
        backsStep[i] = state.$3;
        nextNow.add((state.$1, state.$2));
      }
      tagSteps.add(tagsStep);
      backSteps.add(backsStep);
      now = nextNow;
    }
    if (now.isEmpty) {
      return List.filled(data.length, status.isEmpty ? 'n' : status.first);
    }

    // Sort by score + log P(EOS | tag). Sort indices (same comparator and
    // initial order as sorting the states) so the per-word metadata stays
    // aligned.
    final finalOrder = List<int>.generate(now.length, (i) => i)
      ..sort((a, b) {
        final sa = now[a].$2 + eosBonus[now[a].$1.$2]!;
        final sb = now[b].$2 + eosBonus[now[b].$1.$2]!;
        return sb.compareTo(sa);
      });
    var best = finalOrder.first;

    final out = List<String>.filled(data.length, '');
    for (var t = data.length - 1; t >= 1; t--) {
      out[t] = status[tagSteps[t][best]];
      best = backSteps[t][best];
    }
    out[0] = status[tagSteps[0][best]];
    return out;
  }

  static AddOneProb _loadAdd(BaseProbData data) {
    final p = AddOneProb();
    p.total = data.total;
    p.none = data.none;
    p.d = data.d;
    return p;
  }

  static NormalProb _loadNorm(BaseProbData data) {
    final p = NormalProb();
    p.total = data.total;
    p.none = data.none;
    p.d = data.d;
    return p;
  }

  /// Load the model from `tag.bin`.
  static Future<TnT> load() async {
    final raw = await SnowConfig.instance.loadModelBytes('tag.bin');
    final gz = BinaryFormat.readPayloadFromBytes(
      raw,
      BinaryFormat.typeTag,
      source: 'tag.bin',
    );
    final d = BinaryFormat.readTag(gz);
    final t = TnT(N: d.n)
      ..l1 = d.l1
      ..l2 = d.l2
      ..l3 = d.l3
      ..status = d.status
      ..wd = _loadAdd(d.wd)
      ..eos = _loadAdd(d.eos)
      ..eosd = _loadAdd(d.eosd)
      ..uni = _loadNorm(d.uni)
      ..bi = _loadNorm(d.bi)
      ..tri = _loadNorm(d.tri)
      ..word = d.word.map((k, v) => MapEntry(k, v.toSet()))
      ..trans = d.trans;
    return t;
  }
}

TnT? _shared;
Future<TnT>? _taggerLoading;

/// Lazily-loaded singleton matching snownlp's module-level `tagger`.
/// Repeated concurrent calls share the same in-flight load.
Future<TnT> get tagger async {
  final cached = _shared;
  if (cached != null) return cached;
  return _taggerLoading ??= TnT.load().then((v) => _shared = v);
}

/// Top-level convenience matching `snownlp.tag.tag`.
Future<List<String>> tag(List<String> words) async =>
    (await tagger).tag(words);
