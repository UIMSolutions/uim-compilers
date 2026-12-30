/// Runs complete programs. The files in tests/expected were written by OpenJDK 21.
module examples_test;

import std.algorithm : sort;
import std.array : array;
import std.file : dirEntries, readText, SpanMode;
import std.path : baseName, buildPath, stripExtension;
import uim.compilers.java.domain.tests.runner : check, run;

private size_t runAll(string folder) {
  auto names = dirEntries(folder, "*.java", SpanMode.shallow).array;
  names.sort!((a, b) => a.name < b.name);
  foreach (entry; names) {
    const expected = buildPath("tests", "expected", entry.name.baseName.stripExtension ~ ".txt");
    check(run(readText(entry.name), ["ada"]), readText(expected), entry.name);
  }
  return names.length;
}

unittest {
  assert(runAll(buildPath("data", "examples")) == 4);
  assert(runAll(buildPath("tests", "programs")) == 10);
}
