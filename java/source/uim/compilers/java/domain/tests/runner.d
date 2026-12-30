module uim.compilers.java.domain.tests.runner;

version (unittest):

import std.algorithm : map;
import std.array : join, split;
import std.conv : to;
import uim.compilers.java.domain;

@safe:

/// Compile and run a program, returns everything it printed.
string run(string source, string[] input = null, ExecutionLimits limits = ExecutionLimits.init,
  DLibrary library = null) {
  auto compilation = compileJava(source, library);
  assert(compilation.succeeded, errorsOf(source, library));

  string output;
  MachineHost host;
  host.write = (const(char)[] text) { output ~= text; };
  host.readLine = (out string line) {
    if (input.length == 0) {
      return false;
    }
    line = input[0];
    input = input[1 .. $];
    return true;
  };
  host.secondsSinceEpoch = () => 42.0;
  host.library = library;
  new VirtualMachine(compilation.bytecode, limits, host).run();
  return output;
}

/// All diagnostics of a program, one per line.
string errorsOf(string source, DLibrary library = null) {
  return compileJava(source, library).diagnostics.map!(d => d.toString).join("\n");
}

/// Class with a `main` method that contains the statements, which start in line 1.
string program(string statements, string members = null) {
  return "class Test { public static void main(String[] args) throws Exception { " ~ statements ~ "\n} " ~ members ~ " }";
}

/// Compare and show the first difference on failure.
void check(string actual, string expected, string name = null, size_t line = __LINE__) {
  if (actual == expected) {
    return;
  }
  auto left = expected.split("\n");
  auto right = actual.split("\n");
  size_t i;
  while (i < left.length && i < right.length && left[i] == right[i]) {
    i++;
  }
  assert(false, name ~ " (test line " ~ line.to!string ~ ") differs in line " ~ (i + 1).to!string
      ~ "\nexpected: " ~ (i < left.length ? left[i] : "nothing") ~ "\nactual:   " ~ (i < right.length ? right[i] : "nothing"));
}
