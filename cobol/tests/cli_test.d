/// Exit codes and storage of the command line.
module cli_test;

import std.file : exists, mkdirRecurse, rmdirRecurse, tempDir, write;
import std.path : buildPath;
import std.uuid : randomUUID;
import uim.compilers.cobol.presentation.cli : runCommand;

unittest {
  const directory = buildPath(tempDir, "uim-cobol-" ~ randomUUID.toString);
  mkdirRecurse(directory);
  scope (exit) rmdirRecurse(directory);

  string file(string name, string statements) {
    const path = buildPath(directory, name);
    write(path, "PROGRAM-ID. T. PROCEDURE DIVISION.\n" ~ statements);
    return path;
  }

  const configuration = buildPath(directory, "config.json");
  write(configuration, `{"storage": {"type": "filesystem", "path": "` ~ buildPath(directory, "programs") ~ `"}}`);
  int run(string[] arguments...) {
    return runCommand(["uim-cobol", "--config", configuration] ~ arguments);
  }

  const good = file("good.cob", "CALL 'GCD' USING 4 6.");
  assert(run("run", good) == 0);
  assert(run("check", good) == 0 && run("disasm", good) == 0 && run("functions") == 0);
  assert(run("check", file("bad.cob", "DISPLAY X.")) == 1 && run("run", file("bad.cob", "DISPLAY X.")) == 1);
  assert(run("run", file("fails.cob", "DISPLAY FUNCTION MOD(1 0).")) == 2);
  assert(run("--max-steps", "1000", "run", file("loop.cob", "A. GO TO A.")) == 2);
  assert(run("run") == 64 && run("unknown") == 64 && run() == 64 && run("run", "missing.cob") == 64);
  assert(run("--help") == 0);

  assert(run("save", "demo", good) == 0 && exists(buildPath(directory, "programs", "demo.json")));
  assert(run("list") == 0 && run("show", "demo") == 0 && run("save", "../x", good) == 64);
  assert(run("delete", "demo") == 0 && run("delete", "demo") == 64 && run("show", "demo") == 64);
}
