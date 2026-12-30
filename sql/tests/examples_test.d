/// Runs the shipped examples and compares their results with tests/expected.
module examples_test;

import std.file : dirEntries, readText, SpanMode;
import std.path : baseName, buildPath, stripExtension;
import uim.compilers.sql.domain.tests.runner : check, run;

unittest {
  size_t count;
  foreach (entry; dirEntries("data/examples", "*.sql", SpanMode.shallow)) {
    const expected = buildPath("tests", "expected", entry.name.baseName.stripExtension ~ ".txt");
    check(run(readText(entry.name)), readText(expected));
    count++;
  }
  assert(count == 4);
}
