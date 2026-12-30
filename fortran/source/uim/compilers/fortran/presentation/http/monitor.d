module uim.compilers.fortran.presentation.http.monitor;

version (FortranServer):

import vibe.http.common : HTTPStatusException;
import vibe.http.server;
import uim.compilers.fortran.infrastructure.monitoring;

@safe:

/// Counts the responses of another request handler.
final class MonitoredHandler : HTTPServerRequestHandler {
  private HTTPServerRequestHandler _next;
  private Metrics _metrics;

  this(HTTPServerRequestHandler next, Metrics metrics) {
    _next = next;
    _metrics = metrics;
  }

  void handleRequest(HTTPServerRequest request, HTTPServerResponse response) {
    try {
      _next.handleRequest(request, response);
    } catch (HTTPStatusException error) {
      _metrics.countResponse(error.status);
      throw error;
    } catch (Exception error) {
      _metrics.countResponse(HTTPStatus.internalServerError);
      throw error;
    }
    _metrics.countResponse(sentStatus(response));
  }

  private static int sentStatus(HTTPServerResponse response) {
    // vibe.d answers with 404 if no route wrote a response
    if (!response.headerWritten) {
      return HTTPStatus.notFound;
    }
    // vibe.web.rest sets 406 after it has sent a successful response. A real
    // 406 has no body.
    if (response.statusCode == HTTPStatus.notAcceptable && response.bytesWritten > 0) {
      return HTTPStatus.ok;
    }
    return response.statusCode;
  }
}
