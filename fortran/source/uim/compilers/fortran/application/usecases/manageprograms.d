module uim.compilers.fortran.application.usecases.manageprograms;

import std.algorithm : map;
import std.array : array;
import uim.compilers.fortran.application.dtos;
import uim.compilers.fortran.domain.entities;
import uim.compilers.fortran.domain.exceptions;
import uim.compilers.fortran.ports.gateways;
import uim.compilers.fortran.ports.repositories;
import uim.compilers.fortran.ports.usecases;

@safe:

/// Lists, stores and removes programs.
final class ManagePrograms : IManagePrograms {
  private IProgramRepository _repository;
  private IClock _clock;

  this(IProgramRepository repository, IClock clock) {
    _repository = repository;
    _clock = clock;
  }

  ProgramSummary[] list() {
    return _repository.findAll.map!(program => ProgramSummary(program)).array;
  }

  ProgramDto get(string id) {
    return ProgramDto(find(id));
  }

  ProgramDto save(string id, string title, string source) {
    auto program = Program.isValidId(id) ? _repository.findById(id) : null;
    if (program is null) {
      program = new Program(id, title, source, _clock.now);
    } else {
      program.revise(title, source, _clock.now);
    }
    _repository.save(program);
    return ProgramDto(program);
  }

  void remove(string id) {
    if (!Program.isValidId(id) || !_repository.remove(id)) {
      throw new ProgramNotFoundException(id);
    }
  }

  private Program find(string id) {
    // Invalid ids never reach the repository, which may use them as file names.
    auto program = Program.isValidId(id) ? _repository.findById(id) : null;
    if (program is null) {
      throw new ProgramNotFoundException(id);
    }
    return program;
  }
}
