module uim.compilers.sql.domain.exceptions.errors;

@safe:

/// Base of all expected failures in this package.
class SqlException : Exception {
  this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(message, file, line);
  }
}

/// A statement failed while the script was running.
class SqlRuntimeException : SqlException {
  uint sourceLine;

  this(string message, uint sourceLine = 0, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(message, file, line);
    this.sourceLine = sourceLine;
  }
}

/// A script used more resources than allowed.
class LimitExceededException : SqlRuntimeException {
  this(string message, uint sourceLine = 0, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(message, sourceLine, file, line);
  }
}

/// Data given by a caller violates a business rule.
class ValidationException : SqlException {
  this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(message, file, line);
  }
}

/// A requested program does not exist.
class ProgramNotFoundException : SqlException {
  this(string id, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super("Program '" ~ id ~ "' does not exist", file, line);
  }
}
