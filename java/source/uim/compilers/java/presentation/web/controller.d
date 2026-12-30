module uim.compilers.java.presentation.web.controller;

version (JavaServer):

import vibe.http.common : Cookie, HTTPStatusException;
import vibe.http.router;
import vibe.http.server;
import uim.compilers.java;
import uim.compilers.java.presentation.http.assets;
import uim.compilers.java.presentation.http.executor;
import uim.compilers.java.presentation.http.guard;

@safe:

private enum exampleSource = `import java.util.Scanner;

// Press Run or Ctrl+Enter
public class Factorial {
  static long factorial(int n) {
    return n <= 1 ? 1 : n * factorial(n - 1);
  }

  public static void main(String[] args) {
    System.out.print("How many numbers? ");
    int count = new Scanner(System.in).nextInt();
    for (int i = 1; i <= count; i++) {
      System.out.printf("%d! = %,d%n", i, factorial(i));
    }
  }
}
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
