module uim.compilers.fortran.infrastructure.security.jwt;

import core.time : Duration;
import std.base64 : Base64Exception, Base64URLNoPadding;
import std.datetime : SysTime;
import std.digest : secureEqual;
import std.digest.hmac : HMAC;
import std.digest.sha : SHA256;
import std.exception : enforce;
import std.json : JSONException, JSONType, JSONValue, parseJSON;
import std.string : representation, split;
import uim.compilers.fortran.domain.exceptions;
import uim.compilers.fortran.ports.gateways;

@safe:

/// Issues and verifies JSON Web Tokens signed with HMAC-SHA256.
final class JwtAuthenticator {
  enum minSecretLength = 32;

  private string _secret;
  private IClock _clock;

  this(string secret, IClock clock) {
    enforce!ValidationException(secret.length >= minSecretLength, "The JWT secret needs at least 32 characters");
    _secret = secret;
    _clock = clock;
  }

  string issue(string subject, Duration lifetime) {
    JSONValue payload;
    payload["sub"] = subject;
    payload["exp"] = (_clock.now + lifetime).toUnixTime;
    const content = encode(`{"alg":"HS256","typ":"JWT"}`) ~ "." ~ encode(payload.toString);
    return content ~ "." ~ sign(content);
  }

  /// Returns the subject, or null if the token is not valid.
  string verify(string token) {
    const parts = token.split('.');
    if (parts.length != 3 || !secureEqual(sign(parts[0] ~ "." ~ parts[1]).representation, parts[2].representation)) {
      return null;
    }
    try {
      const header = parseJSON(decode(parts[0]));
      const payload = parseJSON(decode(parts[1]));
      if (header["alg"].str != "HS256" || payload["exp"].type != JSONType.integer
        || payload["exp"].integer <= _clock.now.toUnixTime) {
        return null;
      }
      const subject = payload["sub"].str;
      return subject.length ? subject : null;
    } catch (JSONException) {
      return null;
    } catch (Base64Exception) {
      return null;
    }
  }

  private string sign(string content) {
    auto hmac = HMAC!SHA256(_secret.representation);
    hmac.put(content.representation);
    const digest = hmac.finish();
    return Base64URLNoPadding.encode(digest[]).idup;
  }

  private static string encode(string text) {
    return Base64URLNoPadding.encode(text.representation).idup;
  }

  private static string decode(string text) {
    return (() @trusted => cast(string) Base64URLNoPadding.decode(text))();
  }
}
