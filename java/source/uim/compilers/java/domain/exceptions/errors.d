module uim.compilers.java.domain.exceptions.errors;

@safe:

/// Base of all expected failures in this package.
class JavaException : Exception {
  this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(message, file, line);
  }
}

/// A Java program ended with an exception.
class JavaRuntimeException : JavaException {
  uint sourceLine;

  this(string message, uint sourceLine = 0, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(message, file, line);
    this.sourceLine = sourceLine;
  }
}

/// A Java program used more resources than allowed.
class LimitExceededException : JavaRuntimeException {
  this(string message, uint sourceLine = 0, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(message, sourceLine, file, line);
  }
}

/// Data given by a caller violates a business rule.
class ValidationException : JavaException {
  this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(message, file, line);
  }
}

/// A requested program does not exist.
class ProgramNotFoundException : JavaException {
  this(string id, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super("Program '" ~ id ~ "' does not exist", file, line);
  }
}
