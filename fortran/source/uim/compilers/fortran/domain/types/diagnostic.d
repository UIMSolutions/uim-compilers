module uim.compilers.fortran.domain.types.diagnostic;

import std.format : format;
import uim.compilers.fortran.domain.enumerations;
import uim.compilers.fortran.domain.types.position;

@safe:

/// Message about a source program.
struct Diagnostic {
  Severity severity;
  Position position;
  string message;

  string toString() const {
    return format("%s:%s: %s: %s", position.line, position.column, severity, message);
  }
}

/// Collects diagnostics and stops recording after a sensible number of them.
final class DiagnosticBag {
  enum maxDiagnostics = 50;

  private Diagnostic[] _items;
  private size_t _errorCount;

  void error(Position position, string message) {
    _errorCount++;
    add(Diagnostic(Severity.error, position, message));
  }

  void warning(Position position, string message) {
    add(Diagnostic(Severity.warning, position, message));
  }

  bool hasErrors() const {
    return _errorCount > 0;
  }

  /// Further errors would be dropped, so callers can give up.
  bool isFull() const {
    return _errorCount >= maxDiagnostics;
  }

  /// Diagnostics ordered by their position.
  Diagnostic[] items() {
    import std.algorithm : sort, SwapStrategy;
    import std.typecons : tuple;

    auto sorted = _items.dup;
    sorted.sort!((x, y) => tuple(x.position.line, x.position.column)
        < tuple(y.position.line, y.position.column), SwapStrategy.stable);
    return sorted;
  }

  private void add(Diagnostic item) {
    // Errors always win over warnings when the bag is full.
    if (_items.length < maxDiagnostics) {
      _items ~= item;
    } else if (item.severity == Severity.error) {
      foreach (ref existing; _items) {
        if (existing.severity == Severity.warning) {
          existing = item;
          return;
        }
      }
    }
  }
}
