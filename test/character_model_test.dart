import 'package:snownlp/snownlp.dart';
import 'package:test/test.dart';

void main() {
  group('CharacterBasedGenerativeModel.tag', () {
    late CharacterBasedGenerativeModel model;

    setUpAll(() async {
      model = await CharacterBasedGenerativeModel.load();
    });

    test('uses both leading BOS pairs for the first two characters', () {
      // snownlp's initial state is `(('', 'BOS'), ('', 'BOS'))`; its serialized
      // keys therefore start with `\x01BOS\x01\x01BOS`, not bare `BOS`.
      expect(model.tag('标注'.split('')), ['b', 'e']);
    });

    test('keeps the first state when final scores tie', () {
      // '语繁有雨' ties at `bbsb` / `bbss`; Python's max() keeps the first.
      expect(model.tag('语繁有雨'.split('')), ['b', 'b', 's', 'b']);
    });

    test('resolves an all-zero unknown-character tie to the first tag', () {
      expect(model.tag('0'.split('')), ['b']);
    });
  });
}
