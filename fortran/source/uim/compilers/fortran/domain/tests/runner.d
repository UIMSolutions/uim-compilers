module uim.compilers.fortran.domain.tests.runner;

version (unittest):

import std.algorithm : map;
import std.array : join;
import std.conv : to;
import uim.compilers.fortran.domain;

@safe:

/// Compile and run a program, returns everything it printed.
string run(string source, string[] input = null, ExecutionLimits limits = ExecutionLimits.init) {
  auto compilation = compileFortran(source);
  assert(compilation.succeeded, errorsOf(source));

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
  host.secondsSinceMidnight = () => 42.0;
  VirtualMachine(compilation.bytecode, limits, host).run();
  return output;
}

/// All diagnostics of a program, one per line.
string errorsOf(string source) {
  return compileFortran(source).diagnostics.map!(d => d.toString).join("\n");
}

/// Compare and show both sides on failure.
void check(string actual, string expected, size_t line = __LINE__) {
  assert(actual == expected, "line " ~ line.to!string ~ "\nexpected: " ~ [expected].to!string
      ~ "\nactual:   " ~ [actual].to!string);
}
