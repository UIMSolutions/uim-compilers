module uim.compilers.java.persistence.tests.repositories;

version (unittest):

import std.algorithm : map;
import std.array : array;
import std.datetime : DateTime, SysTime, UTC;
import std.exception : assertThrown;
import std.file : exists, mkdirRecurse, rmdirRecurse, tempDir, write;
import std.path : buildPath;
import std.uuid : randomUUID;
import uim.compilers.java.domain;
import uim.compilers.java.persistence;
import uim.compilers.java.ports;

/// Every repository has to pass the same contract.
private void checkContract(IProgramRepository repository) {
  const now = SysTime(DateTime(2026, 1, 2, 3, 4, 5), UTC());
  assert(repository.findAll.length == 0 && repository.findById("a") is null);

  repository.save(new Program("b", "Second", "class Ä {}\n", now));
  auto program = new Program("a", "First", "class A {}", now);
  repository.save(program);
  program.revise("Changed", "class B {}", now);
  assert(repository.findById("a").title == "First", "changes need a save");
  repository.save(program);

  assert(repository.findAll.map!(p => p.id).array == ["a", "b"]);
  const loaded = repository.findById("a");
  assert(loaded.title == "Changed" && loaded.source == "class B {}" && loaded.revision == 2);
  assert(loaded.createdAt == now && loaded.updatedAt == now);
  assert(repository.findById("b").source == "class Ä {}\n");

  assert(repository.remove("a") && !repository.remove("a"));
  assert(repository.findById("a") is null);
}

unittest {
  checkContract(new MemoryProgramRepository);

  const directory = buildPath(tempDir, "uim-java-" ~ randomUUID.toString);
  scope (exit) {
    if (directory.exists) {
      rmdirRecurse(directory);
    }
  }
  auto storage = new FileStorage(directory, ".json");
  checkContract(new StorageProgramRepository(storage));

  foreach (key; ["", "../x", "a/b", ".hidden"]) {
    assertThrown!JavaException(storage.write(key, "x"));
  }
  write(buildPath(directory, "bad.json"), "{");
  assertThrown!JavaException(new StorageProgramRepository(storage).findById("bad"));
}
