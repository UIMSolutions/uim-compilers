module uim.compilers.cobol.presentation.web.controller;

version (CobolServer):

import vibe.http.common : Cookie, HTTPStatusException;
import vibe.http.router;
import vibe.http.server;
import uim.compilers.cobol;
import uim.compilers.cobol.presentation.http.assets;
import uim.compilers.cobol.presentation.http.executor;
import uim.compilers.cobol.presentation.http.guard;

@safe:

private enum exampleSource = `      * Press Run or Ctrl+Enter
       IDENTIFICATION DIVISION.
       PROGRAM-ID. SAVINGS.
       DATA DIVISION.
       WORKING-STORAGE SECTION.
       01 YEARS       PIC 99.
       01 CURRENT-YEAR PIC 99.
       01 BALANCE     PIC 9(7)V99 VALUE 1000.
       01 SHOWN       PIC $$,$$$,$$9.99.

       PROCEDURE DIVISION.
           DISPLAY "How many years?"
           ACCEPT YEARS
           PERFORM VARYING CURRENT-YEAR FROM 1 BY 1
                 UNTIL CURRENT-YEAR > YEARS
              COMPUTE BALANCE ROUNDED = BALANCE * 1.035
              MOVE BALANCE TO SHOWN
              DISPLAY "Year " CURRENT-YEAR SHOWN
           END-PERFORM
           STOP RUN.
`;

/// Server-side rendered pages and the htmx fragments they load.
final class WebController {
  private Container _container;
  private Executor _executor;
  private Guard _guard;

  this(Container container, Executor executor, Guard guard) {
    _container = container;
    _executor = executor;
    _guard = guard;
  }

  void register(URLRouter router) {
    router.get("/", &showPlayground);
    router.get("/programs", &showPrograms);
    router.get("/status", &showStatus);
    router.get("/login", &showLogin);
    router.post("/login", &login);
    router.post("/logout", &logout);
    router.post("/ui/run", &run);
    router.post("/ui/compile", &compile);
    router.post("/ui/programs", &save);
    router.delete_("/ui/programs/:id", &remove);
  }

  // Pages

  private void showPlayground(HTTPServerRequest request, HTTPServerResponse response) {
    ProgramDto program;
    program.source = exampleSource;
    string input = "5";
    const id = request.query.get("program", "");
    if (id.length) {
      try {
        program = _container.programs.get(id);
        input = "";
      } catch (ProgramNotFoundException error) {
        throw new HTTPStatusException(HTTPStatus.notFound, error.msg);
      }
    }
    const canLogout = _guard.isEnabled;
    response.render!("playground.dt", program, input, canLogout);
  }

  private void showPrograms(HTTPServerRequest request, HTTPServerResponse response) {
    const programs = _container.programs.list;
    const canLogout = _guard.isEnabled;
    response.render!("programs.dt", programs, canLogout);
  }

  private void showStatus(HTTPServerRequest request, HTTPServerResponse response) {
    auto metrics = _container.metrics;
    const settings = _container.settings;
    const canLogout = _guard.isEnabled;
    response.render!("status.dt", metrics, settings, canLogout);
  }

  private void showLogin(HTTPServerRequest request, HTTPServerResponse response) {
    if (!_guard.isEnabled) {
      response.redirect("/");
      return;
    }
    renderLogin(response, null);
  }

  private void login(HTTPServerRequest request, HTTPServerResponse response) {
    const token = request.form.get("token", "");
    if (!_guard.accepts(token)) {
      response.statusCode = HTTPStatus.unauthorized;
      renderLogin(response, "The token is not valid or has expired.");
      return;
    }
    response.cookies[tokenCookie] = createCookie(token);
    response.redirect("/", HTTPStatus.seeOther);
  }

  private void logout(HTTPServerRequest request, HTTPServerResponse response) {
    auto cookie = createCookie("");
    cookie.maxAge = 0;
    cookie.expires = "Thu, 01 Jan 1970 00:00:00 GMT";
    response.cookies[tokenCookie] = cookie;
    response.redirect("/login", HTTPStatus.seeOther);
  }

  private static void renderLogin(HTTPServerResponse response, string error) {
    const canLogout = false;
    response.render!("login.dt", error, canLogout);
  }

  private Cookie createCookie(string value) {
    auto cookie = new Cookie;
    cookie.value = value;
    cookie.path = "/";
    cookie.httpOnly = true;
    cookie.secure = _container.settings.usesTls;
    cookie.sameSite = Cookie.SameSite.strict;
    return cookie;
  }

  // Fragments. Errors are shown in the page, because htmx ignores error responses.

  private void run(HTTPServerRequest request, HTTPServerResponse response) {
    try {
      const result = _executor.run(request.form.get("source", ""), request.form.get("input", ""));
      response.render!("fragments/run.dt", result);
    } catch (ValidationException error) {
      renderMessage(response, "danger", error.msg);
    } catch (HTTPStatusException error) {
      renderMessage(response, "warning", error.msg);
    }
  }

  private void compile(HTTPServerRequest request, HTTPServerResponse response) {
    try {
      const result = _container.compiler.compile(request.form.get("source", ""));
      response.render!("fragments/compile.dt", result);
    } catch (ValidationException error) {
      renderMessage(response, "danger", error.msg);
    }
  }

  private void save(HTTPServerRequest request, HTTPServerResponse response) {
    try {
      const program = _container.programs.save(request.form.get("id", ""), request.form.get("title", ""),
        request.form.get("source", ""));
      response.headers["HX-Replace-Url"] = "/?program=" ~ program.id;
      renderMessage(response, "success", "Saved '" ~ program.title ~ "'.");
    } catch (ValidationException error) {
      renderMessage(response, "danger", error.msg);
    }
  }

  private void remove(HTTPServerRequest request, HTTPServerResponse response) {
    try {
      _container.programs.remove(request.params["id"]);
    } catch (ProgramNotFoundException) {
      // Already gone, so the row can disappear as well
    }
    response.writeBody("", "text/html; charset=utf-8");
  }

  private static void renderMessage(HTTPServerResponse response, string color, string message) {
    response.render!("fragments/message.dt", color, message);
  }
}
