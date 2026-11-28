import 'package:snownlp/snownlp.dart';
import 'package:test/test.dart';

void main() {
  group('SnowNLP facade', () {
    test('basic sentence round-trip', () async {
      final s = SnowNLP('今天天气真好,我们去公园散步。');
      expect(await s.words, ['今天', '天气', '真', '好', ',', '我们', '去', '公园', '散步', '。']);
      expect(s.sentences, ['今天天气真好,我们去公园散步']);
      expect(await s.han, '今天天气真好,我们去公园散步。');
      expect(await s.pinyin, containsAll(<String>['jin', 'tian']));
    });

    test('sentiments is a probability in [0, 1]', () async {
      final s = SnowNLP('这是一段文字');
      expect(await s.sentiments, inInclusiveRange(0.0, 1.0));
    });

    test('tags returns one entry per token', () async {
      final s = SnowNLP('我喜欢这本书');
      final pairs = await s.tags;
      final words = await s.words;
      expect(pairs.length, words.length);
      expect(pairs.first.$1, '我');
    });

    test('tf/idf/sim mirror Python character indexing', () {
      // Python: SnowNLP('今天天气真好'); s.tf has one entry per character,
      // s.sim('明天天气也很好') is scored against each character position.
      final s = SnowNLP('今天天气真好');
      expect(s.tf, [
        {'今': 1},
        {'天': 1},
        {'天': 1},
        {'气': 1},
        {'真': 1},
        {'好': 1},
      ]);
      expect(s.idf['今'], closeTo(1.2992829841302609, 1e-12));
      expect(s.idf['天'], closeTo(0.5877866649021191, 1e-12));
      expect(s.sim('明天天气也很好'), [
        0,
        closeTo(1.1755733298042381, 1e-12),
        closeTo(1.1755733298042381, 1e-12),
        closeTo(1.2992829841302609, 1e-12),
        0,
        closeTo(1.2992829841302609, 1e-12),
      ]);
    });

    test('summary returns up to limit sentences from the doc', () async {
      final doc = '今天天气真好,我们去公园。路上遇到了老朋友,他送了我们一束鲜花。'
          '然后我们一起去吃了午餐,味道非常好。';
      final s = SnowNLP(doc);
      final summary = await s.summary(limit: 2);
      expect(summary.length, 2);
      for (final sentence in summary) {
        expect(doc.contains(sentence), isTrue);
      }
    });

    test('keywords returns up to limit words from the doc', () async {
      final doc = '今天天气真好,我们去公园。路上遇到了老朋友,他送了我们一束鲜花。'
          '然后我们一起去吃了午餐,味道非常好。';
      final s = SnowNLP(doc);
      final kw = await s.keywords(limit: 3);
      expect(kw.length, 3);
    });
  });
}
