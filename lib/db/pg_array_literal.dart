// Postgres one-dimensional array literals (`{a,"b c",NULL}`), for the
// columns that hold a list of keys pointing at another table.
//
// The cell editor sends an array as this text (an untyped parameter the
// server parses into the column's array type), and a driver hands an array
// back either as a Dart List or, for an element type it has no codec for,
// as this text.

/// [elements] as a Postgres array literal. Every element is quoted, so a
/// comma, brace, quote, backslash or the word NULL inside a value stays
/// that value; a Dart `null` element is the SQL NULL.
String encodePgArrayLiteral(List<String?> elements) {
  final parts = [
    for (final element in elements)
      if (element == null)
        'NULL'
      else
        '"${element.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"',
  ];
  return '{${parts.join(',')}}';
}

/// The elements of a one-dimensional Postgres array literal, in order. An
/// unquoted `NULL` is a Dart `null`; a quoted `"NULL"` is the text NULL.
///
/// Throws [FormatException] for text that is not a one-dimensional array
/// literal (a nested array, a dimension prefix like `[1:2]=`, unbalanced
/// quotes): guessing at it could write back a different list.
List<String?> decodePgArrayLiteral(String literal) {
  final text = literal.trim();
  if (!text.startsWith('{') || !text.endsWith('}')) {
    throw FormatException('Not an array literal: $literal');
  }
  final body = text.substring(1, text.length - 1);
  if (body.trim().isEmpty) return const [];
  final out = <String?>[];
  var i = 0;
  while (true) {
    while (i < body.length && body[i] == ' ') {
      i++;
    }
    if (i < body.length && body[i] == '{') {
      throw FormatException('Nested arrays are not supported: $literal');
    }
    if (i < body.length && body[i] == '"') {
      final element = StringBuffer();
      i++;
      var closed = false;
      while (i < body.length) {
        final char = body[i];
        if (char == r'\') {
          if (i + 1 >= body.length) break;
          element.write(body[i + 1]);
          i += 2;
          continue;
        }
        if (char == '"') {
          closed = true;
          i++;
          break;
        }
        element.write(char);
        i++;
      }
      if (!closed) throw FormatException('Unclosed quote in array literal: $literal');
      out.add(element.toString());
    } else {
      final element = StringBuffer();
      while (i < body.length && body[i] != ',') {
        final char = body[i];
        if (char == '"' || char == '{' || char == '}') {
          throw FormatException('Unexpected "$char" in array literal: $literal');
        }
        if (char == r'\') {
          if (i + 1 >= body.length) {
            throw FormatException('Dangling escape in array literal: $literal');
          }
          element.write(body[i + 1]);
          i += 2;
          continue;
        }
        element.write(char);
        i++;
      }
      final raw = element.toString().trim();
      if (raw.isEmpty) throw FormatException('Empty element in array literal: $literal');
      out.add(raw.toUpperCase() == 'NULL' ? null : raw);
    }
    while (i < body.length && body[i] == ' ') {
      i++;
    }
    if (i >= body.length) return out;
    if (body[i] != ',') {
      throw FormatException('Expected "," in array literal: $literal');
    }
    i++;
  }
}
