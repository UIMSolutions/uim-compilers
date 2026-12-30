module uim.compilers.cobol.domain.tests.runner;

version (unittest):

import std.algorithm : map;
import std.array : join;
import std.conv : to;
import std.datetime : DateTime, SysTime, UTC;
import uim.compilers.cobol.domain;

@safe:

/// Compile and run a program, returns everything it printed.
string run(string source, string[] input = null, ExecutionLimits limits = ExecutionLimits.init,
  ExternalFunction[] externals = null) {
  auto compilation = compileCobol(source, externals);
  assert(compilation.succeeded, compilation.diagnostics.to!string);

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
  host.now = () => SysTime(DateTime(2026, 3, 1, 9, 5, 7), UTC());
  VirtualMachine(compilation.bytecode, limits, host).run();
  return output;
}

/// Complete program with the given data items and statements. The data starts in line 2.
string program(string data, string statements) {
  return "ID DIVISION. PROGRAM-ID. T. DATA DIVISION. WORKING-STORAGE SECTION.\n" ~ data
    ~ "\nPROCEDURE DIVISION.\n" ~ statements;
}

string run(string data, string statements, string[] input = null) {
  return run(program(data, statements), input);
}

/// All diagnostics of a program, one per line.
string errorsOf(string source) {
  return compileCobol(source).diagnostics.map!(d => d.toString).join("\n");
}

/// Compare and show both sides on failure.
void check(string actual, string expected, size_t line = __LINE__) {
  assert(actual == expected, "line " ~ line.to!string ~ "\nexpected: " ~ [expected].to!string
      ~ "\nactual:   " ~ [actual].to!string);
}
