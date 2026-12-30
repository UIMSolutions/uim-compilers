module uim.compilers.fortran.presentation.http.assets;

version (FortranServer):

import vibe.http.router;
import vibe.http.server;

@safe:

// Compiled into the binary, so that the service neither needs its source
// directory nor a CDN. The version is part of the path, see views/assets/README.md.
enum tablerCss = "/assets/tabler-1.7.3.min.css";
enum htmxJs = "/assets/htmx-2.0.11.min.js";
enum appCss = "/assets/app.css";
enum appJs = "/assets/app.js";

void registerAssets(URLRouter router) {
  serve!"tabler.min.css"(router, tablerCss, "text/css; charset=utf-8", "public, max-age=31536000, immutable");
  serve!"htmx.min.js"(router, htmxJs, "text/javascript; charset=utf-8", "public, max-age=31536000, immutable");
  serve!"app.css"(router, appCss, "text/css; charset=utf-8", "no-cache");
  serve!"app.js"(router, appJs, "text/javascript; charset=utf-8", "no-cache");
}

private void serve(string file)(URLRouter router, string path, string type, string caching) {
  static immutable content = import("assets/" ~ file);
  router.get(path, (HTTPServerRequest request, HTTPServerResponse response) {
    response.headers["Cache-Control"] = caching;
    response.writeBody(content, type);
  });
}
