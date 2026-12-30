module uim.compilers.fortran.presentation.rest.api;

version (FortranServer):

import vibe.http.common : HTTPMethod;
import vibe.web.rest;
import uim.compilers.fortran.application.dtos;

@safe:

/// REST interface. It also works with vibe.d's RestInterfaceClient.
@path("/api/v1/")
interface IFortranApi {
  @method(HTTPMethod.POST) @path("compile")
  CompileResult compile(string source);

  @method(HTTPMethod.POST) @path("run")
  RunResult run(string source, string input = "");

  @method(HTTPMethod.GET) @path("programs")
  ProgramSummary[] listPrograms();

  @method(HTTPMethod.GET) @path("programs/:id")
  ProgramDto getProgram(string _id);

  @method(HTTPMethod.PUT) @path("programs/:id")
  ProgramDto saveProgram(string _id, string source, string title = "");

  @method(HTTPMethod.DELETE) @path("programs/:id")
  void deleteProgram(string _id);

  @method(HTTPMethod.POST) @path("programs/:id/run")
  RunResult runProgram(string _id, string input = "");
}
