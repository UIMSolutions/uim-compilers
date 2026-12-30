module uim.compilers.basic.application.usecases.compileprogram;

import uim.compilers.basic.application.dtos;
import uim.compilers.basic.application.services;
import uim.compilers.basic.domain.entities;
import uim.compilers.basic.domain.services;
import uim.compilers.basic.ports.usecases;

@safe:

/// Compiles a program and lists its bytecode.
final class CompileProgram : ICompileProgram {
  CompileResult compile(string source) {
    Program.validateSource(source);
    auto compilation = compileBasic(source);
    CompileResult result;
    result.succeeded = compilation.succeeded;
    result.diagnostics = compilation.diagnostics.toDtos;
    if (compilation.succeeded) {
      result.listing = disassemble(compilation.bytecode);
    }
    return result;
  }
}
