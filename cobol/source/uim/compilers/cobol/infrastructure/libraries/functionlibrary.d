module uim.compilers.cobol.infrastructure.libraries.functionlibrary;

import std.algorithm : all, any;
import std.ascii : isAlpha, isDigit, isUpper;
import uim.compilers.cobol.domain.exceptions;
import uim.compilers.cobol.domain.services.functions : findFunction;
import uim.compilers.cobol.domain.types.external;
import uim.compilers.cobol.ports.gateways;

@safe:

/// Collection of D functions. Fill it before the first program runs.
final class FunctionLibrary : IFunctionLibrary {
  private ExternalFunction[] _functions;

  /**
   * Add a function, usually created by `externalFunction`.
   *
   * Everyone who can run programs can call it, and the limits of a run cannot
   * interrupt it. Throws: ValidationException
   */
  FunctionLibrary add(ExternalFunction item) {
    if (!isValidName(item.name)) {
      throw new ValidationException("The function name '" ~ item.name ~ "' has to be a COBOL word in upper case");
    }
    if (findFunction(item.name) >= 0) {
      throw new ValidationException("'" ~ item.name ~ "' is an intrinsic function");
    }
    if (_functions.any!(other => other.name == item.name)) {
      throw new ValidationException("The function '" ~ item.name ~ "' exists twice");
    }
    _functions ~= item;
    return this;
  }

  ExternalFunction[] functions() {
    return _functions;
  }

  private static bool isValidName(string name) pure nothrow @nogc {
    if (name.length == 0 || name[0] == '-' || name[$ - 1] == '-') {
      return false;
    }
    bool hasLetter;
    foreach (char c; name) {
      hasLetter |= isUpper(c);
      if (!isUpper(c) && !isDigit(c) && c != '-') {
        return false;
      }
    }
    return hasLetter;
  }
}

unittest {
  import std.exception : assertThrown;

  auto library = new FunctionLibrary;
  library.add(ExternalFunction("A-1"));
  foreach (name; ["", "a", "-A", "A-", "1", "A B", "A-1", "SQRT", "Ä"]) {
    assertThrown!ValidationException(library.add(ExternalFunction(name)), name);
  }
  assert(library.functions.length == 1);
}
