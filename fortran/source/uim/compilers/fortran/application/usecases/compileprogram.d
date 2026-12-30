module uim.compilers.fortran.application.usecases.compileprogram;

import uim.compilers.fortran.application.dtos;
import uim.compilers.fortran.application.services;
import uim.compilers.fortran.domain.entities;
import uim.compilers.fortran.domain.services;
import uim.compilers.fortran.ports.usecases;

@safe:

/// Compiles a program and lists its bytecode.
final class CompileProgram : ICompileProgram {
  CompileResult compile(string source) {
    Program.validateSource(source);
    auto compilation = compileFortran(source);
    CompileResult result;
    result.succeeded = compilation.succeeded;
    result.diagnostics = compilation.diagnostics.toDtos;
    if (compilation.succeeded) {
      result.listing = disassemble(compilation.bytecode);
    }
    return result;
  }
}
