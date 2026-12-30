module uim.compilers.java.domain.services.library;

import uim.compilers.java.domain.enumerations;
import uim.compilers.java.domain.services.lexer;
import uim.compilers.java.domain.types;

@safe:

/// Class of the Java library before it is parsed.
struct LibraryClass {
  string packageName;
  Token[] tokens;
}

// The library is written in Java and compiled together with every program, but only
// the parts that are in use. See the directory `library`.
private immutable string[] sources = [
  import("lang.java"), import("util.java"), import("function.java"), import("stream.java"), import("io.java"),
  import("dlang.java")
];

private LibraryClass[string] index;

/// Returns null if the library has no such top-level class.
const(LibraryClass)* findLibraryClass(string name) {
  if (index.length == 0) {
    foreach (source; sources) {
      foreach (className, item; splitClasses(source)) {
        index[className] = item;
      }
    }
  }
  return name in index;
}

/// Whether the library has classes in this package.
bool isLibraryPackage(string name) {
  switch (name) {
    case "java.lang", "java.util", "java.util.function", "java.util.stream", "java.io", "dlang": return true;
    default: return false;
  }
}

/// Splits a source file at its top-level classes.
package LibraryClass[string] splitClasses(string source) {
  LibraryClass[string] result;
  auto diagnostics = new DiagnosticBag;
  auto tokens = Lexer(source, diagnostics).tokenize();
  assert(!diagnostics.hasErrors, "The library has lexical errors");

  assert(tokens[0].isKeyword("package"));
  size_t position = 1;
  string packageName;
  while (!tokens[position].isOperator(";")) {
    packageName ~= tokens[position++].text;
  }
  size_t start = ++position;
  string name;
  int depth;
  for (; tokens[position].kind != TokenKind.end; position++) {
    const token = tokens[position];
    if (token.isOperator("{")) {
      depth++;
    } else if (token.isOperator("}")) {
      if (--depth == 0) {
        result[name] = LibraryClass(packageName, tokens[start .. position + 1] ~ tokens[$ - 1]);
        start = position + 1;
        name = null;
      }
    } else if (depth == 0 && name is null && (token.isKeyword("class") || token.isKeyword("interface"))) {
      name = tokens[position + 1].text;
    }
  }
  return result;
}

/// Names of all top-level classes.
string[] libraryClassNames() {
  import std.algorithm : sort;
  import std.array : array;

  findLibraryClass("Object");
  return index.byKey.array.sort.release;
}
