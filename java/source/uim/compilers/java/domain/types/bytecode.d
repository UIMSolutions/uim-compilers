module uim.compilers.java.domain.types.bytecode;

import uim.compilers.java.domain.enumerations;
import uim.compilers.java.domain.types.objects;

@safe:

/// One instruction of the stack machine.
struct Instruction {
  Opcode opcode;
  int a;
  int b;
}

/// Part of a method in which exceptions are caught.
struct Handler {
  int start;
  int end;     /// First instruction behind the part
  int address; /// Continue here with the exception on the stack
  int type;    /// Class number, -1 for everything
  int depth;   /// Entries of the operand stack that are kept
}

/// Addresses of a switch.
final class SwitchTable {
  int[long] integers;
  int[wstring] texts;
  int otherwise;
}

/// Compiled method, constructor, initializer or lambda.
final class Code {
  string name;            /// Class and method for messages and listings
  Instruction[] instructions;
  uint[] lines;           /// Source line of every instruction
  Handler[] handlers;     /// Inner ones first
  int parameterCount;     /// Including `this`
  int localCount;
  int stackSize;
  bool isLibrary;         /// Errors are reported at the call in the program
  bool returnsValue;
  string native;          /// Name of the implementation in the virtual machine
  int classIndex;         /// Class that has to be initialized before a static call
  Value[] constants;
}

/// Class as it exists at runtime.
final class RuntimeClass {
  int index;
  string name;            /// Simple name
  string qualifiedName;   /// Result of Class.getName()
  int superclass = -1;
  size_t[] ancestors;     /// Bit set with the numbers of all supertypes and the class itself
  bool isInterface;
  bool isThrowable;
  bool isTextBuilder;
  bool isForeign;         /// Stands for a class or struct written in D
  bool isLibrary;
  int fieldCount;
  int initializer = -1;   /// Method number
  int[int] implementations; /// Method number for every selector

  TypeKind elementKind;   /// Of arrays, otherwise `error`
  int element = -1;       /// Class of the elements of arrays

  bool isArray() const {
    return elementKind != TypeKind.error;
  }

  bool isSubclassOf(int other) const {
    const word = other / (size_t.sizeof * 8);
    return word < ancestors.length && (ancestors[word] >> (other % (size_t.sizeof * 8)) & 1);
  }
}

/// Result of a successful compilation.
struct Bytecode {
  Code[] methods;
  RuntimeClass[] classes;
  string[] selectors;     /// Signatures of the virtual methods for messages
  SwitchTable[] tables;
  wstring[] texts;        /// Every text constant exists once
  int staticCount;
  int main;
  int describe;           /// Selector of Throwable.toString()
  int[string] classNumbers; /// Classes of the library that the machine uses itself
}
