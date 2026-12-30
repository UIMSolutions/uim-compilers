module uim.compilers.cobol.domain.types.external;

import uim.compilers.cobol.domain.types.decimal;

@safe:

/// Argument or result of an external function. Only one of both members is used.
struct ExternalValue {
  Decimal number;
  const(dchar)[] text;
}

struct ExternalParameter {
  string name;
  bool isText;
  bool isWritten; /// The function changes the argument
}

/// Function written in D that COBOL programs can call.
struct ExternalFunction {
  string name;                    /// Upper case
  ExternalParameter[] parameters;
  bool hasResult;
  bool givesText;

  /// Changes the arguments with `isWritten`. Every exception becomes an exception of the CALL statement.
  ExternalValue delegate(ExternalValue[] arguments) @safe call;

  /// Can it be used in expressions? Functions that write to arguments need CALL.
  bool isExpression() const pure nothrow @nogc {
    foreach (ref parameter; parameters) {
      if (parameter.isWritten) {
        return false;
      }
    }
    return hasResult;
  }

  /// Short description such as `GCD(a: number, b: number): number`. Lambdas have no parameter names.
  string toString() const pure {
    static string typeOf(bool isText) {
      return isText ? "text" : "number";
    }

    string result = name ~ "(";
    foreach (i, ref parameter; parameters) {
      result ~= (i ? ", " : "") ~ (parameter.isWritten ? "ref " : "")
        ~ (parameter.name.length ? parameter.name ~ ": " : "") ~ typeOf(parameter.isText);
    }
    return result ~ ")" ~ (hasResult ? ": " ~ typeOf(givesText) : "");
  }
}
