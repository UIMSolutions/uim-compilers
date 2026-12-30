module uim.compilers.cobol.presentation.http.server;

version (CobolServer):

import std.getopt : defaultGetoptPrinter, getopt, GetOptException;
import std.process : environment;
import std.stdio : stderr;
import vibe.core.core : runApplication;
import vibe.core.log : logInfo;
import vibe.http.router;
import vibe.http.server;
import vibe.stream.tls : createTLSContext, TLSContextKind;
import uim.compilers.cobol;
import uim.compilers.cobol.presentation.http.assets;
import uim.compilers.cobol.presentation.http.executor;
import uim.compilers.cobol.presentation.http.guard;
import uim.compilers.cobol.presentation.http.monitor;
import uim.compilers.cobol.presentation.rest;
import uim.compilers.cobol.presentation.web;

/**
 * Run the server until it is terminated. Returns the exit code of the process.
 *
 * Params: library = D functions for the programs, null for the default ones
 */
int serve(string[] arguments, IFunctionLibrary library = null) {
  string configuration;
  Container container;
  try {
    auto options = getopt(arguments,
      "config|c", "Configuration file (default: config/default.yaml)", &configuration);
    if (options.helpWanted) {
      defaultGetoptPrinter("Usage: uim-cobol-server [options]", options.options);
      return 0;
    }
    container = new Container(loadSettings(configuration, environment.toAA), new SystemClock, library);
  } catch (GetOptException error) {
    stderr.writeln(error.msg);
    return 64;
  } catch (CobolException error) {
    stderr.writeln("Error: ", error.msg);
    return 64;
  }

  configureLogging(container.settings.logLevel);
  auto listener = listenHTTP(createServerSettings(container.settings), createHandler(container));
  scope (exit) listener.stopListening();
  if (container.authenticator is null) {
    logInfo("Authentication is disabled");
  }
  // The arguments were handled above, vibe.d must not parse them again
  string[] unused = arguments[0 .. 1];
  return runApplication(&unused);
}

private HTTPServerSettings createServerSettings(Settings settings) {
  auto result = new HTTPServerSettings;
  result.bindAddresses = [settings.host];
  result.port = settings.port;
  result.maxRequestSize = 2 * 1024 * 1024;
  result.serverString = "uim-cobol";
  if (settings.usesTls) {
    result.tlsContext = createTLSContext(TLSContextKind.server);
    result.tlsContext.useCertificateChainFile(settings.tlsCertificate);
    result.tlsContext.usePrivateKeyFile(settings.tlsKey);
  }
  return result;
}

/// All routes of the service. Separate from `serve`, so that tests can use them without a socket.
HTTPServerRequestHandler createHandler(Container container) {
  auto guard = new Guard(container.authenticator);
  auto executor = new Executor(container);
  auto router = new URLRouter;
  router.any("*", &guard.handle);
  router.get("/health", (HTTPServerRequest request, HTTPServerResponse response) @safe {
    response.writeJsonBody(["status": "ok"]);
  });
  router.get("/metrics", (HTTPServerRequest request, HTTPServerResponse response) @safe {
    response.writeBody(container.metrics.toPrometheus, "text/plain; version=0.0.4; charset=utf-8");
  });
  registerAssets(router);
  registerApi(router, container, executor);
  new WebController(container, executor, guard).register(router);
  return new MonitoredHandler(router, container.metrics);
}
