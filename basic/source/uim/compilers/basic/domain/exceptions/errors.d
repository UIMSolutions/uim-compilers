module uim.compilers.basic.domain.exceptions.errors;

@safe:

/// Base of all expected failures in this package.
class BasicException : Exception {
  this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(message, file, line);
  }
}

/// A BASIC program failed while running.
class BasicRuntimeException : BasicException {
  uint sourceLine;

  this(string message, uint sourceLine = 0, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(message, file, line);
    this.sourceLine = sourceLine;
  }
}

/// A BASIC program used more resources than allowed.
class LimitExceededException : BasicRuntimeException {
  this(string message, uint sourceLine = 0, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(message, sourceLine, file, line);
  }
}

/// Data given by a caller violates a business rule.
class ValidationException : BasicException {
  this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(message, file, line);
  }
}

/// A requested program does not exist.
class ProgramNotFoundException : BasicException {
  this(string id, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super("Program '" ~ id ~ "' does not exist", file, line);
  }
}
