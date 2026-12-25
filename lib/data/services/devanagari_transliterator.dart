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
    'ळ': 'l',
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
      final ch = String.fromCharCode(runes[i]);

      if (_vowels.containsKey(ch)) {
        out.write(_vowels[ch]);
        continue;
      }

      // Check consonant (+ optional nukta)
      String? baseConsonant;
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
          final isWordEnd = next.isEmpty || !(_consonants.containsKey(next) || _matras.containsKey(next) || next == _anusvara || next == _chandrabindu);
          out.write(baseConsonant);
          if (!isWordEnd) {
            out.write('a');
          } else if (baseConsonant.length == 1 && i > 0) {
            // Keep implicit 'a' only if preceded by virama (cluster at end).
            final prev = String.fromCharCode(runes[i - 1]);
            if (prev == _virama) out.write('a');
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
