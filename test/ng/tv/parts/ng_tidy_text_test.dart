import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/parts/ng_fit_lines.dart';

void main() {
  group('ngTidyText', () {
    test('puts the missing space after a sentence end', () {
      expect(
        ngTidyText('A long investigation.But then it ends!Nobody knows?Maybe.'),
        'A long investigation. But then it ends! Nobody knows? Maybe.',
      );
    });
    test('keeps abbreviations and normal spacing', () {
      expect(ngTidyText('The U.S.A. and Dr.Who  were   there.'), 'The U.S.A. and Dr.Who were there.');
    });
    test('handles a closing quote', () {
      expect(ngTidyText('He said "stop."Then left.'), 'He said "stop." Then left.');
    });
  });
}
