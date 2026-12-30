module uim.compilers.java.application.usecases.compileprogram;

import uim.compilers.java.application.dtos;
import uim.compilers.java.application.services;
import uim.compilers.java.domain.entities;
import uim.compilers.java.domain.services;
import uim.compilers.java.ports.usecases;

@safe:

/// Compiles a program and lists its bytecode.
final class CompileProgram : ICompileProgram {
  CompileResult compile(string source) {
    Program.validateSource(source);
    auto compilation = compileJava(source);
    CompileResult result;
    result.succeeded = compilation.succeeded;
    result.diagnostics = compilation.diagnostics.toDtos;
    if (compilation.succeeded) {
      result.listing = disassemble(compilation.bytecode);
    }
    return result;
  }
}
