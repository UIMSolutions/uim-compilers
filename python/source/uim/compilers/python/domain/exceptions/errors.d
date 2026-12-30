module uim.compilers.python.domain.exceptions.errors;

@safe:

/// Base of all expected failures in this package.
class PythonException : Exception {
  this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(message, file, line);
  }
}

/// A Python program ended with an exception.
class PythonRuntimeException : PythonException {
  uint sourceLine;

  this(string message, uint sourceLine = 0, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(message, file, line);
    this.sourceLine = sourceLine;
  }
}

/// A Python program used more resources than allowed.
class LimitExceededException : PythonRuntimeException {
  this(string message, uint sourceLine = 0, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(message, sourceLine, file, line);
  }
}

/// Data given by a caller violates a business rule.
class ValidationException : PythonException {
  this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(message, file, line);
  }
}

/// A requested program does not exist.
class ProgramNotFoundException : PythonException {
  this(string id, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super("Program '" ~ id ~ "' does not exist", file, line);
  }
}
