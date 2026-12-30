/// End-to-end tests of the server over a local socket.
module http_test;

import core.time : seconds;
import std.algorithm : canFind;
import std.conv : to;
import std.array : replicate;
import vibe.core.core : exitEventLoop, runEventLoop, runTask;
import vibe.data.json : Json, parseJsonString;
import vibe.http.client;
import vibe.http.server;
import vibe.stream.operations : readAllUTF8;
import uim.compilers.sql;
import uim.compilers.sql.presentation.http.server : createHandler;

private struct Reply {
  int status;
  string[string] headers;
  string text;

  Json json() {
    return parseJsonString(text);
  }
}

/// Server with in-memory storage on a free port
private final class TestServer {
  Container container;
  string base;
  private HTTPListener _listener;

  this(Settings settings) {
    settings.storage = StorageKind.memory;
    container = new Container(settings);
    auto options = new HTTPServerSettings;
    options.bindAddresses = ["127.0.0.1"];
    options.port = 0;
    _listener = listenHTTP(options, createHandler(container));
    base = "http://127.0.0.1:" ~ _listener.bindAddresses[0].port.to!string;
  }

  void stop() {
    _listener.stopListening();
  }

  Reply send(HTTPMethod method, string path, Json json = Json.undefined, string[string] headers = null,
    string[string] form = null) {
    Reply reply;
    requestHTTP(base ~ path, (scope HTTPClientRequest request) {
      request.method = method;
      foreach (name, value; headers) {
        request.headers[name] = value;
      }
      if (form !is null) {
        request.writeFormBody(form);
      } else if (json.type != Json.Type.undefined) {
        request.writeJsonBody(json);
      }
    }, (scope HTTPClientResponse response) {
      reply.status = response.statusCode;
      foreach (name, value; response.headers.byKeyValue) {
        reply.headers[name] = value;
      }
      foreach (name, cookie; response.cookies.byKeyValue) {
        reply.headers["cookie:" ~ name] = cookie.value;
      }
      reply.text = response.bodyReader.readAllUTF8;
    });
    return reply;
  }
}

/// Run a test inside of the vibe.d event loop
private void withServer(Settings settings, void delegate(TestServer) test) {
  Throwable failure;
  runTask(() nothrow {
    try {
      auto server = new TestServer(settings);
      scope (exit) server.stop();
      test(server);
    } catch (Throwable error) {
      failure = error;
    }
    exitEventLoop();
  });
  runEventLoop();
  if (failure !is null) {
    throw failure;
  }
}

// REST API
unittest {
  withServer(Settings.init, (server) {
    auto reply = server.send(HTTPMethod.POST, "/api/v1/run",
      Json(["source": Json("CREATE TABLE t (a INT, b TEXT); INSERT INTO t VALUES (1, NULL); SELECT * FROM t")]));
    assert(reply.status == 200, reply.text);
    assert(reply.json["status"].get!string == "completed");
    assert(reply.json["results"].length == 3 && reply.json["results"][1]["message"].get!string == "1 row inserted");
    const table = reply.json["results"][2];
    assert(table["columns"][0]["type"].get!string == "integer" && table["columns"][1]["name"].get!string == "b");
    assert(table["rows"].toString == `[["1",null]]`, reply.text);

    reply = server.send(HTTPMethod.POST, "/api/v1/run", Json(["source": Json("SELECT 1;\nSELECT 1 / 0")]));
    assert(reply.json["status"].get!string == "runtimeError" && reply.json["errorLine"].get!int == 2);
    assert(reply.json["results"][0]["rows"].length == 1);

    reply = server.send(HTTPMethod.POST, "/api/v1/compile", Json(["source": Json("SELECT 1)")]));
    assert(!reply.json["succeeded"].get!bool && reply.json["diagnostics"].length == 1);
    assert(server.send(HTTPMethod.POST, "/api/v1/run", Json(["title": Json("x")])).status == 400);
    assert(server.send(HTTPMethod.POST, "/api/v1/run", Json(["source": Json("-".replicate(300_000))])).status == 400);

    reply = server.send(HTTPMethod.PUT, "/api/v1/programs/demo",
      Json(["source": Json("SELECT 'hi'"), "title": Json("Demo")]));
    assert(reply.status == 200 && reply.json["revision"].get!int == 1, reply.text);
    assert(server.send(HTTPMethod.PUT, "/api/v1/programs/Bad.Id", Json(["source": Json("")])).status == 400);
    assert(server.send(HTTPMethod.GET, "/api/v1/programs").json.length == 1);
    assert(server.send(HTTPMethod.GET, "/api/v1/programs/demo").json["title"].get!string == "Demo");
    reply = server.send(HTTPMethod.POST, "/api/v1/programs/demo/run", Json.emptyObject);
    assert(reply.json["results"][0]["rows"][0][0].get!string == "hi", reply.text);
    assert(server.send(HTTPMethod.DELETE, "/api/v1/programs/demo").status < 300);
    assert(server.send(HTTPMethod.GET, "/api/v1/programs/demo").status == 404);

    assert(server.send(HTTPMethod.GET, "/health").json["status"].get!string == "ok");
    const metrics = server.send(HTTPMethod.GET, "/metrics").text;
    assert(metrics.canFind("sql_runs_total{status=\"completed\"} 2"), metrics);
    assert(metrics.canFind("sql_http_responses_total{class=\"4xx\"} 4"), metrics);
  });
}

// Web pages
unittest {
  withServer(Settings.init, (server) {
    foreach (path; ["/", "/programs", "/status", "/assets/tabler-1.7.3.min.css", "/assets/htmx-2.0.11.min.js",
        "/assets/app.css", "/assets/app.js"]) {
      assert(server.send(HTTPMethod.GET, path).status == 200, path);
    }
    assert(server.send(HTTPMethod.GET, "/?program=missing").status == 404);

    // Results and names are escaped
    enum attack = "<script>alert(1)</script>";
    auto reply = server.send(HTTPMethod.POST, "/ui/run", Json.undefined, null,
      ["source": "SELECT '" ~ attack ~ "' AS \"" ~ attack ~ "\""]);
    assert(reply.text.canFind("&lt;script&gt;") && !reply.text.canFind(attack), reply.text);
    reply = server.send(HTTPMethod.POST, "/ui/programs", Json.undefined, null,
      ["id": "x", "title": "\"" ~ attack, "source": "\n</textarea>" ~ attack]);
    assert(reply.status == 200 && !reply.text.canFind(attack), reply.text);
    assert(!server.send(HTTPMethod.GET, "/programs").text.canFind(attack));
    assert(!server.send(HTTPMethod.GET, "/?program=x").text.canFind(attack));

    // The editor shows exactly the stored text, without added whitespace
    server.container.programs.save("exact", null, "\n  -- x\n");
    reply = server.send(HTTPMethod.GET, "/?program=exact");
    assert(reply.text.canFind(">&#10;&#10;  -- x&#10;</textarea>"), reply.text);

    reply = server.send(HTTPMethod.POST, "/ui/compile", Json.undefined, null, ["source": "SELECT 1 = NULL"]);
    assert(reply.text.canFind("Use IS NULL") && reply.text.canFind("line 1"), reply.text);

    // Other sites must not use the browser of the user
    reply = server.send(HTTPMethod.POST, "/ui/run", Json.undefined, ["Origin": "http://evil.example"],
      ["source": "SELECT 1"]);
    assert(reply.status == 403);
    assert(server.send(HTTPMethod.POST, "/ui/run", Json.undefined, ["Origin": server.base],
        ["source": "SELECT 1"]).status == 200);
  });
}

// Authentication
unittest {
  Settings settings;
  settings.jwtSecret = "0123456789".replicate(4);
  withServer(settings, (server) {
    assert(server.send(HTTPMethod.GET, "/health").status == 200);
    assert(server.send(HTTPMethod.GET, "/metrics").status == 401);
    assert(server.send(HTTPMethod.GET, "/api/v1/programs").status == 401);
    assert(server.send(HTTPMethod.GET, "/").headers.get("Location", "") == "/login");
    assert(server.send(HTTPMethod.POST, "/ui/run", Json.undefined, ["HX-Request": "true"], ["source": ""]).status == 401);

    const token = server.container.authenticator.issue("ann", 60.seconds);
    assert(server.send(HTTPMethod.GET, "/api/v1/programs", Json.undefined, ["Authorization": "Bearer " ~ token]).status == 200);
    assert(server.send(HTTPMethod.GET, "/api/v1/programs", Json.undefined, ["Authorization": "Bearer x" ~ token]).status == 401);

    assert(server.send(HTTPMethod.POST, "/login", Json.undefined, null, ["token": "wrong"]).status == 401);
    const reply = server.send(HTTPMethod.POST, "/login", Json.undefined, null, ["token": token]);
    assert(reply.status == 303 && reply.headers.get("cookie:sql_token", "") == token);
    assert(server.send(HTTPMethod.GET, "/", Json.undefined, ["Cookie": "sql_token=" ~ token]).status == 200);
  });
}

// A busy script neither blocks other requests nor runs forever
unittest {
  Settings settings;
  settings.maxSeconds = 1;
  settings.maxConcurrentRuns = 1;
  settings.limits.maxSteps = ulong.max;
  enum slowScript = "WITH RECURSIVE t (n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM t WHERE n < 1000)
    SELECT COUNT(*) FROM t a, t b, t c, t d";
  withServer(settings, (server) {
    Reply slow;
    auto task = runTask(() nothrow {
      try {
        slow = server.send(HTTPMethod.POST, "/api/v1/run", Json(["source": Json(slowScript)]));
      } catch (Exception) {
      }
    });
    import vibe.core.core : sleep;
    import core.time : msecs;

    sleep(200.msecs);
    assert(server.send(HTTPMethod.GET, "/health").status == 200);
    assert(slow.status == 0, "health check was blocked");
    assert(server.send(HTTPMethod.POST, "/api/v1/run", Json(["source": Json("SELECT 1")])).status == 503);
    task.join();
    assert(slow.json["status"].get!string == "limitExceeded", slow.text);
    assert(slow.json["error"].get!string.canFind("too long"));
    assert(server.send(HTTPMethod.POST, "/api/v1/run", Json(["source": Json("SELECT 1")])).status == 200);
  });
}
