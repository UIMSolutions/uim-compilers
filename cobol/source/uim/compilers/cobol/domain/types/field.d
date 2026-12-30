module uim.compilers.cobol.domain.types.field;

import uim.compilers.cobol.domain.enumerations;
import uim.compilers.cobol.domain.types.decimal;

@safe:

/// Highest and lowest characters. All other characters are in between.
enum dchar highValue = '\U0010FFFF', lowValue = '\0';

/// Initial content of a field.
enum ValueKind {
  none,
  number,
  text,
  fill /// Repeated text, used for figurative constants
}

/// Storage layout of a data item. The items of all programs share one list.
struct Field {
  string name;             /// Empty for FILLER
  FieldKind kind;
  int offset;              /// First character, relative to the argument for LINKAGE items
  int length;              /// Characters of one element
  int argument = -1;       /// Index of the CALL argument that provides the storage
  int digits;
  int decimals;
  SignKind sign;
  string mask;             /// Expanded picture of edited items
  bool isJustified;
  bool isBlankWhenZero;

  int occurs;              /// Elements of a table, 0 for a single item
  int minimum;             /// Smallest number of elements with DEPENDING ON
  int sizeField = -1;      /// Item with the current number of elements

  int parent = -1;
  int[] children;
  bool isRedefinition;
  bool isIndex;            /// Declared by INDEXED BY or USAGE INDEX

  ValueKind valueKind;
  Decimal number;
  dstring text;

  /// Characters of all elements.
  long totalLength() const pure nothrow @nogc {
    return cast(long) length * (occurs ? occurs : 1);
  }
}

/// Key of a sorted or searched table.
struct TableKey {
  int field;
  int offset; /// Relative to the element
  bool isDescending;
}
