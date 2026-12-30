module uim.compilers.python.application.usecases.compileprogram;

import uim.compilers.python.application.dtos;
import uim.compilers.python.application.services;
import uim.compilers.python.domain.entities;
import uim.compilers.python.domain.services;
import uim.compilers.python.ports.usecases;

@safe:

/// Compiles a program and lists its bytecode.
final class CompileProgram : ICompileProgram {
  CompileResult compile(string source) {
    Program.validateSource(source);
    auto compilation = compilePython(source);
    CompileResult result;
    result.succeeded = compilation.succeeded;
    result.diagnostics = compilation.diagnostics.toDtos;
    if (compilation.succeeded) {
      result.listing = disassemble(compilation.bytecode);
    }
    return result;
  }
}
