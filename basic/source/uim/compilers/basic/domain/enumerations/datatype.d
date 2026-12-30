module uim.compilers.basic.domain.enumerations.datatype;

/// Static type of an expression or variable.
enum DataType {
  number,  /// 64 bit floating point (default, suffix `!` or `#`)
  integer, /// 32 bit signed integer (suffix `%` or `&`)
  text     /// UTF-8 string (suffix `$`)
}
