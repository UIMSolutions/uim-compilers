module uim.compilers.python.ports.usecases.programs;

import uim.compilers.python.application.dtos;
import uim.compilers.python.domain.types.limits;
import uim.compilers.python.ports.gateways;

@safe:

/// Driving port: check and translate a program.
interface ICompileProgram {
  CompileResult compile(string source);
}

/// Driving port: run a program.
interface IRunProgram {
  /**
   * Compile and run a program with the given console.
   *
   * Params:
   *   checkpoint = called regularly while the program runs. It may switch to
   *     other tasks, or throw a LimitExceededException to abort the program.
   */
  RunResult run(string source, IConsole console, ExecutionLimits limits, void delegate() @safe checkpoint = null);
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
