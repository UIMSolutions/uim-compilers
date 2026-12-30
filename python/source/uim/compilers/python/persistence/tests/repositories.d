module uim.compilers.python.persistence.tests.repositories;

version (unittest):

import std.algorithm : map;
import std.array : array;
import std.datetime : DateTime, SysTime, UTC;
import std.exception : assertThrown;
import std.file : exists, mkdirRecurse, rmdirRecurse, tempDir, write;
import std.path : buildPath;
import std.uuid : randomUUID;
import uim.compilers.python.domain;
import uim.compilers.python.persistence;
import uim.compilers.python.ports;

/// Every repository has to pass the same contract.
private void checkContract(IProgramRepository repository) {
  const now = SysTime(DateTime(2026, 1, 2, 3, 4, 5), UTC());
  assert(repository.findAll.length == 0 && repository.findById("a") is null);

  repository.save(new Program("b", "Second", "print('ä')\n", now));
  auto program = new Program("a", "First", "print(1)", now);
  repository.save(program);
  program.revise("Changed", "print(2)", now);
  assert(repository.findById("a").title == "First", "changes need a save");
  repository.save(program);

  assert(repository.findAll.map!(p => p.id).array == ["a", "b"]);
  const loaded = repository.findById("a");
  assert(loaded.title == "Changed" && loaded.source == "print(2)" && loaded.revision == 2);
  assert(loaded.createdAt == now && loaded.updatedAt == now);
  assert(repository.findById("b").source == "print('ä')\n");

  assert(repository.remove("a") && !repository.remove("a"));
  assert(repository.findById("a") is null);
}

unittest {
  checkContract(new MemoryProgramRepository);

  const directory = buildPath(tempDir, "uim-python-" ~ randomUUID.toString);
  scope (exit) {
    if (directory.exists) {
      rmdirRecurse(directory);
    }
  }
  auto storage = new FileStorage(directory, ".json");
  checkContract(new StorageProgramRepository(storage));

  foreach (key; ["", "../x", "a/b", ".hidden"]) {
    assertThrown!PythonException(storage.write(key, "x"));
  }
  write(buildPath(directory, "bad.json"), "{");
  assertThrown!PythonException(new StorageProgramRepository(storage).findById("bad"));
}
