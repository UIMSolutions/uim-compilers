/// Runs the shipped examples and compares their output with tests/expected.
module examples_test;

import std.file : dirEntries, readText, SpanMode;
import std.path : baseName, buildPath, stripExtension;
import uim.compilers.fortran.domain.tests.runner : check, run;

unittest {
  size_t count;
  foreach (entry; dirEntries("data/examples", "*.f90", SpanMode.shallow)) {
    const expected = buildPath("tests", "expected", entry.name.baseName.stripExtension ~ ".txt");
    check(run(readText(entry.name), ["ada"]), readText(expected));
    count++;
  }
  assert(count == 5);
}
