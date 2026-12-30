/// Selected parts of the standard library of D for Java programs.
module uim.compilers.java.infrastructure.phobos;

import std.conv : to;
import std.datetime.date : Date, DateTime, TimeOfDay;
import std.digest : LetterCase, toHexString;
import std.digest.crc : crc32Of;
import std.digest.md : md5Of;
import std.digest.sha : sha1Of, sha256Of, sha512Of;
import std.exception : enforce;
import std.mathspecial;
import uim.compilers.java.domain.services.dlibrary;

@safe:

/**
 * Library that is also safe for programs of strangers.
 *
 * It only contains functions without access to the system, whose duration is
 * about proportional to the size of their arguments.
 */
DLibrary createPhobosLibrary() {
  auto library = new DLibrary;
  library.addFunctions!(md5, sha1, sha256, sha512, crc32)("dlang.Digests");
  library.addFunctions!(encodeBase64, decodeBase64, encodeUri, decodeUri, toHex, toBytes, toText)("dlang.Codecs");
  library.addFunctions!(gamma, logGamma, beta, digamma, erf, erfc, normalDistribution, normalDistributionInverse)("dlang.SpecialMath");
  library.addFunctions!(levenshteinDistance, soundex, capitalize, wrap)("dlang.Texts");
  library.addFunctions!(nameBasedUuid, isUuid)("dlang.Uuids");
  library.addType!Date("dlang.Date").addType!TimeOfDay("dlang.TimeOfDay").addType!DateTime("dlang.DateTime");
  return library;
}

private:

string hex(const(ubyte)[] bytes) {
  return bytes.toHexString!(LetterCase.lower);
}

const(ubyte)[] utf8(string text) {
  return cast(const(ubyte)[]) text;
}

// Digests, as hexadecimal numbers. Text is encoded as UTF-8.
string md5(string text) { return md5(text.utf8); }
string md5(const ubyte[] bytes) { const digest = md5Of(bytes); return hex(digest[]); }
string sha1(string text) { return sha1(text.utf8); }
string sha1(const ubyte[] bytes) { const digest = sha1Of(bytes); return hex(digest[]); }
string sha256(string text) { return sha256(text.utf8); }
string sha256(const ubyte[] bytes) { const digest = sha256Of(bytes); return hex(digest[]); }
string sha512(string text) { return sha512(text.utf8); }
string sha512(const ubyte[] bytes) { const digest = sha512Of(bytes); return hex(digest[]); }

long crc32(string text) { return crc32(text.utf8); }
long crc32(const ubyte[] bytes) {
  const digest = crc32Of(bytes);
  return digest[0] | digest[1] << 8 | digest[2] << 16 | cast(long) digest[3] << 24;
}

// Codecs
string encodeBase64(const ubyte[] bytes) {
  import std.base64 : Base64;

  return Base64.encode(bytes).idup;
}

ubyte[] decodeBase64(string text) {
  import std.base64 : Base64;

  return Base64.decode(text);
}

string encodeUri(string text) @trusted {
  import std.uri : encodeComponent;

  return encodeComponent(text);
}

string decodeUri(string text) @trusted {
  import std.uri : decodeComponent;

  return decodeComponent(text);
}

string toHex(const ubyte[] bytes) {
  return hex(bytes);
}

ubyte[] toBytes(string text) {
  return text.utf8.dup;
}

string toText(const ubyte[] bytes) {
  import std.utf : validate;

  auto text = (() @trusted => cast(string) bytes.idup)();
  validate(text);
  return text;
}

// Texts
int levenshteinDistance(string x, string y) {
  import std.algorithm : distance = levenshteinDistance;

  enforce(x.length * y.length <= 1_000_000, "The texts are too long to compare");
  return cast(int) distance(x, y);
}

string soundex(string text) {
  import std.string : code = soundex;

  return code(text).idup;
}

string capitalize(string text) {
  import std.uni : asCapitalized;

  return text.asCapitalized.to!string;
}

string wrap(string text, int columns = 80) {
  import std.string : wrapLines = wrap;

  enforce(columns > 0, "The number of columns has to be positive");
  return wrapLines(text, columns);
}

// Uuids
string nameBasedUuid(string name) {
  import std.uuid : sha1UUID;

  return sha1UUID(name).toString;
}

bool isUuid(string text) {
  import std.uuid : parseUUID, UUIDParsingException;

  try {
    parseUUID(text);
    return true;
  } catch (UUIDParsingException) {
    return false;
  }
}
