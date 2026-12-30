module uim.compilers.fortran.persistence.mappers.programmapper;

import std.conv : to;
import std.datetime : SysTime;
import std.json : JSONValue, parseJSON;
import uim.compilers.fortran.domain.entities;
import uim.compilers.fortran.domain.exceptions;
import uim.compilers.fortran.persistence.records;

@safe:

ProgramRecord toRecord(const Program program) {
  return ProgramRecord(program.id, program.title, program.source, program.revision,
    program.createdAt.toUTC.toISOExtString, program.updatedAt.toUTC.toISOExtString);
}

Program toEntity(const ProgramRecord record) {
  return new Program(record.id, record.title, record.source, record.revision,
    SysTime.fromISOExtString(record.createdAt), SysTime.fromISOExtString(record.updatedAt));
}

string toJson(const ProgramRecord record) {
  JSONValue json;
  json["id"] = record.id;
  json["title"] = record.title;
  json["source"] = record.source;
  json["revision"] = record.revision;
  json["createdAt"] = record.createdAt;
  json["updatedAt"] = record.updatedAt;
  return json.toPrettyString;
}

/// The id comes from the storage key. Throws: FortranException for damaged records.
ProgramRecord recordFromJson(string id, string text) {
  try {
    const json = parseJSON(text);
    return ProgramRecord(id, json["title"].str, json["source"].str, json["revision"].integer.to!uint,
      json["createdAt"].str, json["updatedAt"].str);
  } catch (Exception error) {
    throw new FortranException("The stored program '" ~ id ~ "' is damaged: " ~ error.msg);
  }
}
