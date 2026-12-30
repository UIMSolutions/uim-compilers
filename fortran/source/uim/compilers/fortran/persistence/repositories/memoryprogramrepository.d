module uim.compilers.fortran.persistence.repositories.memoryprogramrepository;

import std.algorithm : sort;
import uim.compilers.fortran.domain.entities;
import uim.compilers.fortran.ports.repositories;

@safe:

/// Keeps programs in memory. They are lost when the process ends.
final class MemoryProgramRepository : IProgramRepository {
  private Program[string] _programs;

  Program[] findAll() {
    Program[] result;
    foreach (id; _programs.keys.sort) {
      result ~= copy(_programs[id]);
    }
    return result;
  }

  Program findById(string id) {
    auto program = id in _programs;
    return program is null ? null : copy(*program);
  }

  void save(Program program) {
    _programs[program.id] = copy(program);
  }

  bool remove(string id) {
    return _programs.remove(id);
  }

  /// Callers must not change stored programs without calling `save`.
  private static Program copy(Program program) {
    return new Program(program.id, program.title, program.source, program.revision,
      program.createdAt, program.updatedAt);
  }
}
