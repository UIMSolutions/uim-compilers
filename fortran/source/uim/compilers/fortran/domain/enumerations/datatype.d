module uim.compilers.fortran.domain.enumerations.datatype;

/// Static type of an expression or variable.
enum DataType {
  integer, /// 64 bit signed integer
  real_,   /// 64 bit floating point
  logical, /// Stored as the integers 0 and 1
  text     /// UTF-8 string (CHARACTER)
}

/// Fortran name of a type, for messages.
string displayName(DataType type) @safe pure nothrow @nogc {
  final switch (type) {
    case DataType.integer: return "INTEGER";
    case DataType.real_: return "REAL";
    case DataType.logical: return "LOGICAL";
    case DataType.text: return "CHARACTER";
  }
}

bool isNumeric(DataType type) @safe pure nothrow @nogc {
  return type == DataType.integer || type == DataType.real_;
}
