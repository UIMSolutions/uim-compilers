module uim.compilers.fortran.ports.repositories.programrepository;

import uim.compilers.fortran.domain.entities;

@safe:

/// Driven port: storage of programs.
interface IProgramRepository {
  /// All programs ordered by id.
  Program[] findAll();

  /// Returns null if the program does not exist.
  Program findById(string id);

  /// Insert or replace a program.
  void save(Program program);

  /// Returns false if the program did not exist.
  bool remove(string id);
}
