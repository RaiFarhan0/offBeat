/// Lightweight pure-Dart Devanagari-to-Roman transliterator for Hindi/Urdu song lyrics.
class DevanagariTransliterator {
  static final RegExp _devanagariRegex = RegExp(r'[\u0900-\u097F]');

  static bool containsDevanagari(String text) => _devanagariRegex.hasMatch(text);

  static const Map<String, String> _vowels = {
    'अ': 'a',
    'आ': 'aa',
    'इ': 'i',
    'ई': 'ee',
    'उ': 'u',
    'ऊ': 'oo',
    'ऋ': 'ri',
    'ए': 'e',
    'ऐ': 'ai',
    'ओ': 'o',
    'औ': 'au',
    'ऑ': 'o',
    'ऍ': 'e',
  };

  static const Map<String, String> _matras = {
    'ा': 'aa',
    'ि': 'i',
    'ी': 'ee',
    'ु': 'u',
    'ू': 'oo',
    'ृ': 'ri',
    'े': 'e',
    'ै': 'ai',
    'ो': 'o',
    'ौ': 'au',
    'ॉ': 'o',
    'ॅ': 'e',
  };

  static const Map<String, String> _consonants = {
    'क': 'k',
    'ख': 'kh',
    'ग': 'g',
    'घ': 'gh',
    'ङ': 'ng',
    'च': 'ch',
    'छ': 'chh',
    'ज': 'j',
    'झ': 'jh',
    'ञ': 'ny',
    'ट': 't',
    'ठ': 'th',
    'ड': 'd',
    'ढ': 'dh',
    'ण': 'n',
    'त': 't',
    'थ': 'th',
    'द': 'd',
    'ध': 'dh',
    'न': 'n',
    'प': 'p',
    'फ': 'ph',
    'ब': 'b',
    'भ': 'bh',
    'म': 'm',
    'य': 'y',
    'र': 'r',
    'ल': 'l',
    'व': 'v',
    'श': 'sh',
    'ष': 'sh',
    'स': 's',
    'ह': 'h',
    'क़': 'q',
    'ख़': 'kh',
    'ग़': 'gh',
    'ज़': 'z',
    'ड़': 'r',
    'ढ़': 'rh',
    'फ़': 'f',
    'य़': 'y',
    // NFC precomposed nukta consonants (U+0958–U+095F)
    '\u0958': 'q',
    '\u0959': 'kh',
    '\u095A': 'gh',
    '\u095B': 'z',
    '\u095C': 'r',
    '\u095D': 'rh',
    '\u095E': 'f',
    '\u095F': 'y',
    'ळ': 'l',
  };

  static const Map<String, String> _conjuncts = {
    'क्ष': 'ksh',
    'त्र': 'tr',
    'ज्ञ': 'gy',
  };

  static const String _virama = '्';
  static const String _nukta = '़';
  static const String _anusvara = 'ं';
  static const String _chandrabindu = 'ँ';
  static const String _visarga = 'ः';

  /// Converts Devanagari script into readable Romanized Hindi/Urdu text.
  static String toRoman(String input) {
    if (!containsDevanagari(input)) return input;

    final out = StringBuffer();
    final runes = input.runes.toList();

    for (var i = 0; i < runes.length; i++) {
      // Match 3-rune conjuncts (क्ष, त्र, ज्ञ) before single-rune lookup.
      if (i + 2 < runes.length) {
        final tri = String.fromCharCodes([runes[i], runes[i + 1], runes[i + 2]]);
        final conj = _conjuncts[tri];
        if (conj != null) {
          final nextAfter = i + 3 < runes.length ? String.fromCharCode(runes[i + 3]) : '';
          i += 2;
          if (_matras.containsKey(nextAfter)) {
            out.write(conj);
            out.write(_matras[nextAfter]);
            i++;
          } else if (nextAfter == _virama) {
            out.write(conj);
            i++;
          } else {
            out.write(conj);
            final isWordEnd = nextAfter.isEmpty ||
                !(_consonants.containsKey(nextAfter) ||
                    _vowels.containsKey(nextAfter) ||
                    nextAfter == _anusvara ||
                    nextAfter == _chandrabindu ||
                    nextAfter == _visarga);
            if (!isWordEnd) out.write('a');
          }
          continue;
        }
      }

      final ch = String.fromCharCode(runes[i]);

      if (_vowels.containsKey(ch)) {
        out.write(_vowels[ch]);
        continue;
      }

      // Check consonant (+ optional nukta)
      String? baseConsonant;
      final startIdx = i;
      if (_consonants.containsKey(ch)) {
        baseConsonant = _consonants[ch];
        if (i + 1 < runes.length && String.fromCharCode(runes[i + 1]) == _nukta) {
          final combined = ch + _nukta;
          if (_consonants.containsKey(combined)) {
            baseConsonant = _consonants[combined];
          }
          i++;
        }
      }

      if (baseConsonant != null) {
        // Look ahead for virama or matra
        final next = i + 1 < runes.length ? String.fromCharCode(runes[i + 1]) : '';
        if (next == _virama) {
          out.write(baseConsonant);
          i++;
        } else if (_matras.containsKey(next)) {
          out.write(baseConsonant);
          out.write(_matras[next]);
          i++;
        } else {
          // Determine whether trailing schwa 'a' should be dropped at word end.
          final isWordEnd = next.isEmpty ||
              !(_consonants.containsKey(next) ||
                  _vowels.containsKey(next) ||
                  _matras.containsKey(next) ||
                  next == _anusvara ||
                  next == _chandrabindu ||
                  next == _visarga);
          out.write(baseConsonant);
          if (!isWordEnd) {
            out.write('a');
          } else if (startIdx > 0 &&
              String.fromCharCode(runes[startIdx - 1]) == _virama) {
            // Keep implicit 'a' on final cluster preceded by virama.
            out.write('a');
          }
        }
        continue;
      }

      if (ch == _anusvara || ch == _chandrabindu) {
        out.write('n');
      } else if (ch == _visarga) {
        out.write('h');
      } else if (ch == '।') {
        out.write('.');
      } else if (ch == '॥') {
        out.write('..');
      } else {
        out.write(ch);
      }
    }

    return out.toString().replaceAll(RegExp(r' {2,}'), ' ').trim();
  }
}
