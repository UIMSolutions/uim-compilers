module uim.compilers.sql.ports.usecases.programs;

import uim.compilers.sql.application.dtos;
import uim.compilers.sql.domain.types.limits;
import uim.compilers.sql.ports.gateways;

@safe:

/// Driving port: check a program and show its execution plans.
interface ICompileProgram {
  CompileResult compile(string source);
}

/// Driving port: run a program.
interface IRunProgram {
  /**
   * Compile and run a program in a new database. The results are written while it runs.
   *
   * Params:
   *   checkpoint = called regularly while the program runs. It may switch to
   *     other tasks, or throw a LimitExceededException to abort the program.
   */
  RunResult run(string source, IResultWriter writer, ExecutionLimits limits, void delegate() @safe checkpoint = null);
}

/// Driving port: manage stored programs.
interface IManagePrograms {
  ProgramSummary[] list();

  /// Throws: ProgramNotFoundException
  ProgramDto get(string id);

  /// Create or update a program. Throws: ValidationException
  ProgramDto save(string id, string title, string source);

  /// Throws: ProgramNotFoundException
  void remove(string id);
}
