module uim.compilers.python.presentation.rest.controller;

version (PythonServer):

import vibe.http.common : HTTPStatusException;
import vibe.http.router : URLRouter;
import vibe.http.status : HTTPStatus;
import vibe.web.rest : registerRestInterface;
import uim.compilers.python;
import uim.compilers.python.presentation.http.executor;
import uim.compilers.python.presentation.rest.api;

@safe:

void registerApi(URLRouter router, Container container, Executor executor) {
  router.registerRestInterface(new PythonApi(container, executor));
}

/// Translates between HTTP and the use cases.
final class PythonApi : IPythonApi {
  private Container _container;
  private Executor _executor;

  this(Container container, Executor executor) {
    _container = container;
    _executor = executor;
  }

  CompileResult compile(string source) {
    return translated(() => _container.compiler.compile(source));
  }

  RunResult run(string source, string input) {
    return translated(() => _executor.run(source, input));
  }

  ProgramSummary[] listPrograms() {
    return translated(() => _container.programs.list);
  }

  ProgramDto getProgram(string _id) {
    return translated(() => _container.programs.get(_id));
  }

  ProgramDto saveProgram(string _id, string source, string title) {
    return translated(() => _container.programs.save(_id, title, source));
  }

  void deleteProgram(string _id) {
    translated(() { _container.programs.remove(_id); return true; });
  }

  RunResult runProgram(string _id, string input) {
    return translated(() => _executor.run(_container.programs.get(_id).source, input));
  }

  private static T translated(T)(T delegate() @safe action) {
    try {
      return action();
    } catch (ValidationException error) {
      throw new HTTPStatusException(HTTPStatus.badRequest, error.msg);
    } catch (ProgramNotFoundException error) {
      throw new HTTPStatusException(HTTPStatus.notFound, error.msg);
    }
  }
}
