module uim.compilers.python.domain.services.errors;

import uim.compilers.python.domain.exceptions;
import uim.compilers.python.domain.services.registry;
import uim.compilers.python.domain.types;

@safe:

/// Carries an exception of the running program through the virtual machine.
final class RaisedException : PythonException {
  ExceptionObject value;

  /// Exceptions are part of the normal control flow of programs, collecting a D
  /// stack trace for each of them would be far too slow.
  private static final class NoTrace : Throwable.TraceInfo {
    int opApply(scope int delegate(ref const(char[]))) const { return 0; }
    int opApply(scope int delegate(ref size_t, ref const(char[]))) const { return 0; }
    override string toString() const { return null; }
  }

  this(ExceptionObject value) {
    super(value.type.name);
    this.value = value;
    info = new NoTrace;
  }
}

/// Create an exception with a message.
RaisedException raised(string type, string message) {
  return new RaisedException(new ExceptionObject(builtinClass(type), [Value(new TextObject(message))]));
}

RaisedException typeError(string message) { return raised("TypeError", message); }
RaisedException valueError(string message) { return raised("ValueError", message); }
RaisedException indexError(string message) { return raised("IndexError", message); }
RaisedException attributeError(string message) { return raised("AttributeError", message); }
RaisedException overflowError(string message) { return raised("OverflowError", message); }
RaisedException runtimeError(string message) { return raised("RuntimeError", message); }
RaisedException divisionError(string message) { return raised("ZeroDivisionError", message); }

/// The key itself is the argument of the exception.
RaisedException keyError(Value key) {
  return new RaisedException(new ExceptionObject(builtinClass("KeyError"), [key]));
}
