module uim.compilers.sql.domain.types.datatype;

import uim.compilers.sql.domain.enumerations;

@safe:

/// Declared type of a column or cast.
struct DataType {
  DataKind kind;
  string name;    /// Spelling for messages, such as VARCHAR(100)
  uint length;    /// Maximum characters of a text or digits of a decimal, 0 is unlimited
  ubyte scale;    /// Fraction digits of a decimal with a length
  ubyte bits = 64; /// Size of an integer

  /// Type without any restrictions
  static DataType of(DataKind kind) {
    return DataType(kind, kind.nameOf);
  }
}
