module uim.compilers.python.domain.types.scopes;

import uim.compilers.python.domain.types.position;

@safe:

enum ScopeKind {
  module_,
  class_,
  function_
}

/// Where the value of a name is stored.
enum Storage {
  local,
  cell,
  global,
  namespace /// Class body
}

/// Use of a name inside of one scope.
struct Symbol {
  string name;
  Position position; /// First use
  bool isBound;
  bool isParameter;
  bool isGlobal;     /// Declared with `global`
  bool isNonlocal;   /// Declared with `nonlocal`
}

/// Names of a module, class body or function. Filled by the analyzer.
final class Scope {
  ScopeKind kind;
  string name;
  Scope parent;
  Scope[] children;
  bool isGenerator;
  bool isComprehension;

  Symbol[] symbols;
  private size_t[string] _positions;
  string[] captured;  /// Own variables used by nested functions
  string[] free;      /// Variables of surrounding functions
  int[string] cells;  /// Cell of every captured and free variable
  int[string] locals; /// Local of every other variable

  this(ScopeKind kind, string name, Scope parent) {
    this.kind = kind;
    this.name = name;
    this.parent = parent;
    if (parent !is null) {
      parent.children ~= this;
    }
  }

  Symbol* find(string name) return {
    auto position = name in _positions;
    return position is null ? null : &symbols[*position];
  }

  /// Find or create a symbol
  Symbol* use(string name, Position position) return {
    if (auto known = find(name)) {
      return known;
    }
    _positions[name] = symbols.length;
    symbols ~= Symbol(name, position);
    return &symbols[$ - 1];
  }

  Storage storageOf(string name) {
    auto symbol = find(name);
    if (symbol !is null && kind == ScopeKind.class_ && symbol.isBound && !symbol.isGlobal && !symbol.isNonlocal) {
      return Storage.namespace;
    }
    if (name in cells && !(symbol !is null && symbol.isGlobal)) {
      return Storage.cell;
    }
    return name in locals ? Storage.local : Storage.global;
  }
}
