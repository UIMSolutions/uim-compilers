module uim.compilers.cobol.infrastructure.libraries.standard;

import std.base64 : Base64;
import std.digest : LetterCase, Order, toHexString;
import std.digest.crc : crc32Of;
import std.digest.sha : sha256Of;
import std.math : cbrt, hypot;
import std.numeric : gcd;
import std.string : representation;
import std.uri : encodeComponent;
import std.utf : validate;
import uim.compilers.cobol.infrastructure.libraries.binding;
import uim.compilers.cobol.infrastructure.libraries.functionlibrary;

/**
 * Some useful functions of Phobos.
 *
 * The web service offers them to untrusted programs. That is why they have no
 * side effects and need only linear time.
 */
FunctionLibrary addStandardFunctions(FunctionLibrary library) @safe {
  return library
    .add(externalFunction!((string text) => Base64.encode(text.representation).idup)("BASE64-ENCODE"))
    .add(externalFunction!decodeBase64("BASE64-DECODE"))
    .add(externalFunction!((double x) => cbrt(x))("CBRT"))
    .add(externalFunction!((string text) => toHexString!(LetterCase.lower, Order.decreasing)(crc32Of(text)).idup)("CRC32"))
    .add(externalFunction!((long a, long b) => gcd(positive(a), positive(b)))("GCD"))
    .add(externalFunction!((double x, double y) => hypot(x, y))("HYPOT"))
    .add(externalFunction!((string text) => sha256Of(text).toHexString!(LetterCase.lower).idup)("SHA256"))
    .add(externalFunction!((string text) @trusted => encodeComponent(text))("URL-ENCODE"));
}

private ulong positive(long number) @safe pure nothrow @nogc {
  return number < 0 ? -cast(ulong) number : number;
}

/// Throws: an exception if the text is not Base64 or the result is not a text.
private string decodeBase64(string code) @safe {
  const bytes = Base64.decode(code);
  // `assumeUTF` would end a debug build here instead of throwing an exception
  const text = (() @trusted => cast(const(char)[]) bytes)();
  validate(text);
  return text.idup;
}
