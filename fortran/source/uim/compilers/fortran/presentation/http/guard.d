module uim.compilers.fortran.presentation.http.guard;

version (FortranServer):

import std.algorithm : startsWith;
import std.uni : icmp;
import vibe.http.server;
import uim.compilers.fortran.infrastructure.security;

@safe:

enum tokenCookie = "fortran_token";

/// Checks every request before it reaches a handler.
final class Guard {
  private JwtAuthenticator _authenticator;

  /// Params: authenticator = null to disable authentication
  this(JwtAuthenticator authenticator) {
    _authenticator = authenticator;
  }

  bool isEnabled() const {
    return _authenticator !is null;
  }

  bool accepts(string token) {
    return _authenticator !is null && _authenticator.verify(token) !is null;
  }

  void handle(HTTPServerRequest request, HTTPServerResponse response) {
    response.headers["X-Content-Type-Options"] = "nosniff";
    response.headers["Referrer-Policy"] = "same-origin";
    response.headers["Content-Security-Policy"] = "default-src 'self'; img-src 'self' data:; "
      ~ "style-src 'self' 'unsafe-inline'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'";

    const path = request.requestPath.toString;
    const isApi = path.startsWith("/api/");
    if (!isSameOrigin(request)) {
      deny(response, HTTPStatus.forbidden, "Cross-origin requests are not allowed");
      return;
    }
    if (_authenticator is null || path == "/health" || path == "/login" || path.startsWith("/assets/")) {
      return;
    }

    const header = request.headers.get("Authorization", "");
    const token = header.length > 7 && icmp(header[0 .. 7], "Bearer ") == 0
      ? header[7 .. $] : request.cookies.get(tokenCookie, "");
    if (accepts(token)) {
      return;
    }
    if (isApi || path == "/metrics") {
      response.headers["WWW-Authenticate"] = "Bearer";
      deny(response, HTTPStatus.unauthorized, "A valid access token is required");
    } else if ("HX-Request" in request.headers) {
      response.headers["HX-Redirect"] = "/login";
      deny(response, HTTPStatus.unauthorized, "Please sign in");
    } else {
      response.redirect("/login");
    }
  }

  /// Browsers send Origin with every request that can change something.
  private static bool isSameOrigin(HTTPServerRequest request) {
    if (request.method == HTTPMethod.GET || request.method == HTTPMethod.HEAD) {
      return true;
    }
    const origin = request.headers.get("Origin", "");
    const host = request.headers.get("Host", "");
    return origin.length == 0 || origin == "http://" ~ host || origin == "https://" ~ host;
  }

  private static void deny(HTTPServerResponse response, HTTPStatus status, string message) {
    response.statusCode = status;
    response.writeJsonBody(["statusMessage": message]);
  }
}
