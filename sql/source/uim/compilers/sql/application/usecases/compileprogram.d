module uim.compilers.sql.application.usecases.compileprogram;

import uim.compilers.sql.application.dtos;
import uim.compilers.sql.application.services;
import uim.compilers.sql.domain.entities;
import uim.compilers.sql.domain.services;
import uim.compilers.sql.ports.usecases;

@safe:

/// Checks a script and shows its execution plans.
final class CompileProgram : ICompileProgram {
  CompileResult compile(string source) {
    Program.validateSource(source);
    auto compilation = compileSql(source);
    CompileResult result;
    result.succeeded = compilation.succeeded;
    result.diagnostics = compilation.diagnostics.toDtos;
    if (compilation.succeeded) {
      result.listing = explain(compilation.script);
    }
    return result;
  }
}
