module uim.compilers.java.domain.types.constant;

import uim.compilers.java.domain.enumerations;

@safe:

/// Value that is known at compile time. `class_` stands for texts.
struct Constant {
  TypeKind kind = TypeKind.error;
  long integer;
  double floating = 0;
  wstring text;

  static Constant of(TypeKind kind, long value) {
    Constant result;
    result.kind = kind;
    result.integer = value;
    return result;
  }

  static Constant of(TypeKind kind, double value) {
    Constant result;
    result.kind = kind;
    result.floating = value;
    return result;
  }

  static Constant of(bool value) {
    return of(TypeKind.boolean, cast(long) value);
  }

  static Constant of(wstring value) {
    Constant result;
    result.kind = TypeKind.class_;
    result.text = value;
    return result;
  }

  bool isDefined() const { return kind != TypeKind.error; }
  bool isText() const { return kind == TypeKind.class_; }
  bool isFloating() const { return kind == TypeKind.float_ || kind == TypeKind.double_; }
  bool isTrue() const { return kind == TypeKind.boolean && integer != 0; }
  bool isFalse() const { return kind == TypeKind.boolean && integer == 0; }

  double asDouble() const {
    return isFloating ? floating : cast(double) integer;
  }
}
