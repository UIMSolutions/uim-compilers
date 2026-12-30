module uim.compilers.cobol.application.usecases.compileprogram;

import uim.compilers.cobol.application.dtos;
import uim.compilers.cobol.application.services;
import uim.compilers.cobol.domain.entities;
import uim.compilers.cobol.domain.services;
import uim.compilers.cobol.ports.gateways;
import uim.compilers.cobol.ports.usecases;

@safe:

/// Compiles a program and lists its bytecode.
final class CompileProgram : ICompileProgram {
  private IFunctionLibrary _library;

  /// Params: library = D functions for the programs, may be null
  this(IFunctionLibrary library = null) {
    _library = library;
  }

  CompileResult compile(string source) {
    Program.validateSource(source);
    auto compilation = compileCobol(source, _library is null ? null : _library.functions);
    CompileResult result;
    result.succeeded = compilation.succeeded;
    result.diagnostics = compilation.diagnostics.toDtos;
    if (compilation.succeeded) {
      result.listing = disassemble(compilation.bytecode);
    }
    return result;
  }
}
