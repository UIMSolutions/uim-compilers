module uim.compilers.sql.domain.types.value;

import uim.compilers.sql.domain.enumerations;

@safe:

/// One SQL value. The default is NULL.
struct Value {
  DataKind kind;
  ubyte scale;       /// Fraction digits of a decimal
  union {
    long integer;    /// Boolean, integer, unscaled decimal, day number or microseconds
    double floating;
  }
  string text;

pure nothrow @nogc:

  static Value ofBoolean(bool value) {
    return ofKind(DataKind.boolean, value);
  }

  static Value ofInteger(long value) {
    return ofKind(DataKind.integer, value);
  }

  static Value ofDecimal(long unscaled, ubyte scale) {
    auto result = ofKind(DataKind.decimal, unscaled);
    result.scale = scale;
    return result;
  }

  static Value ofFloating(double value) {
    Value result;
    result.kind = DataKind.floating;
    result.floating = value;
    return result;
  }

  static Value ofText(string value) {
    Value result;
    result.kind = DataKind.text;
    result.text = value;
    return result;
  }

  /// Boolean, integer, date or timestamp
  static Value ofKind(DataKind kind, long value) {
    Value result;
    result.kind = kind;
    result.integer = value;
    return result;
  }

  bool isNull() const {
    return kind == DataKind.none;
  }

  /// Conditions only accept TRUE, neither FALSE nor NULL.
  bool isTrue() const {
    return kind == DataKind.boolean && integer != 0;
  }
}
