module uim.compilers.cobol.domain.exceptions.errors;

@safe:

/// Base of all expected failures in this package.
class CobolException : Exception {
  this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(message, file, line);
  }
}

/// A COBOL program failed while running.
class CobolRuntimeException : CobolException {
  uint sourceLine;

  this(string message, uint sourceLine = 0, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(message, file, line);
    this.sourceLine = sourceLine;
  }
}

/// A COBOL program used more resources than allowed.
class LimitExceededException : CobolRuntimeException {
  this(string message, uint sourceLine = 0, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(message, sourceLine, file, line);
  }
}

/// Data given by a caller violates a business rule.
class ValidationException : CobolException {
  this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(message, file, line);
  }
}

/// A requested program does not exist.
class ProgramNotFoundException : CobolException {
  this(string id, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super("Program '" ~ id ~ "' does not exist", file, line);
  }
}
