module uim.compilers.sql.domain.enumerations.datakind;

/// Kind of a value at runtime. The numeric kinds are ordered by their generality.
enum DataKind : ubyte {
  none, /// NULL, or an expression that is always NULL
  boolean,
  integer,
  decimal,
  floating,
  text,
  date,
  timestamp
}

@safe pure nothrow @nogc:

bool isNumeric(DataKind kind) {
  return kind >= DataKind.integer && kind <= DataKind.floating;
}

bool isTemporal(DataKind kind) {
  return kind >= DataKind.date;
}

/// Name for messages
string nameOf(DataKind kind) {
  final switch (kind) {
    case DataKind.none: return "null";
    case DataKind.boolean: return "boolean";
    case DataKind.integer: return "integer";
    case DataKind.decimal: return "decimal";
    case DataKind.floating: return "double";
    case DataKind.text: return "text";
    case DataKind.date: return "date";
    case DataKind.timestamp: return "timestamp";
  }
}
