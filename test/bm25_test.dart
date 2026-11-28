import 'package:snownlp/snownlp.dart';
import 'package:test/test.dart';

void main() {
  group('BM25', () {
    test('init computes df/idf and f', () {
      final b = BM25([
        ['a', 'b', 'c'],
        ['a', 'd', 'e'],
      ]);
      expect(b.D, 2);
      expect(b.f[0], {'a': 1, 'b': 1, 'c': 1});
      expect(b.f[1], {'a': 1, 'd': 1, 'e': 1});
      // 'a' appears in 2 of 2 docs, so idf = log(0.5/2.5) < 0
      expect(b.idf['a']! < 0, isTrue);
      // 'b' appears in 1 of 2 docs, so idf = log(1.5/1.5) = 0
      expect(b.idf['b']!, 0);
      // 'c' appears in 1 of 2 docs too
      expect(b.idf['c']!, 0);
    });

    test('string constructor indexes characters like Python snownlp', () {
      // Python: BM25('今天天气真好') -> D=6, avgdl=1.0
      final b = BM25('今天天气真好');

      expect(b.D, 6);
      expect(b.avgdl, 1.0);
      expect(b.f, [
        {'今': 1},
        {'天': 1},
        {'天': 1},
        {'气': 1},
        {'真': 1},
        {'好': 1},
      ]);
      expect(b.df, {'今': 1, '天': 2, '气': 1, '真': 1, '好': 1});
      expect(b.idf['今'], closeTo(1.2992829841302609, 1e-12));
      expect(b.idf['天'], closeTo(0.5877866649021191, 1e-12));
      expect(b.idf['气'], closeTo(1.2992829841302609, 1e-12));
      expect(b.idf['真'], closeTo(1.2992829841302609, 1e-12));
      expect(b.idf['好'], closeTo(1.2992829841302609, 1e-12));
    });

    test('simall treats a string query as characters', () {
      final b = BM25('今天天气真好');

      // Python: bm25.simall('明天天气也很好')
      expect(b.simall('明天天气也很好'), [
        0,
        closeTo(1.1755733298042381, 1e-12),
        closeTo(1.1755733298042381, 1e-12),
        closeTo(1.2992829841302609, 1e-12),
        0,
        closeTo(1.2992829841302609, 1e-12),
      ]);
      // A String and an equivalent pre-tokenised query must agree.
      expect(
        b.simall(['明', '天', '天', '气', '也', '很', '好']),
        b.simall('明天天气也很好'),
      );
    });

    test('repeated characters produce negative idf', () {
      // Python: BM25('哈哈哈') -> D=3, df={'哈': 3}, idf=-1.9459...
      final b = BM25('哈哈哈');
      expect(b.D, 3);
      expect(b.df, {'哈': 3});
      expect(b.idf['哈'], closeTo(-1.9459101490553135, 1e-12));
      expect(
        b.simall('哈哈哈'),
        everyElement(closeTo(-5.83773044716594, 1e-12)),
      );
      expect(
        b.simall('哈'),
        everyElement(closeTo(-1.9459101490553135, 1e-12)),
      );
    });

    test('astral characters count as one code point', () {
      // Python strings iterate code points, so '😀' is a single token.
      final b = BM25('a😀b');
      expect(b.D, 3);
      expect([for (final d in b.docs) d.single], ['a', '😀', 'b']);
      expect(b.idf.keys, containsAll(<String>['a', '😀', 'b']));
    });

    test('empty string yields an empty index', () {
      // Python raises ZeroDivisionError in BM25(''); we keep an empty index.
      final b = BM25('');
      expect(b.D, 0);
      expect(b.avgdl, 0);
      expect(b.f, isEmpty);
      expect(b.idf, isEmpty);
      expect(b.simall('任何'), isEmpty);
    });

    test('a list of strings is a corpus of character documents', () {
      // Python: BM25(['ab', 'ac']) -> D=2, f=[{'a':1,'b':1},{'a':1,'c':1}]
      final b = BM25(['ab', 'ac']);
      expect(b.D, 2);
      expect(b.docs, [
        ['a', 'b'],
        ['a', 'c'],
      ]);
      expect(b.f, [
        {'a': 1, 'b': 1},
        {'a': 1, 'c': 1},
      ]);
    });

    test('sim returns 0 for an empty query', () {
      final b = BM25([
        ['a', 'b'],
      ]);
      expect(b.simall(const []).first, 0);
      expect(b.simall('').first, 0);
    });

    test('simall matches sim for every index', () {
      final b = BM25([
        ['a', 'b', 'c'],
        ['a', 'd', 'e'],
        ['b', 'd', 'f'],
      ]);
      final all = b.simall(['a']);
      expect(all.length, 3);
      for (var i = 0; i < 3; i++) {
        expect(all[i], b.sim(['a'], i));
      }
    });
  });
}
