package java.lang;

// Classes of java.lang. Methods with the modifier `native` are implemented in natives.d.

public class Object {
  public final native Class<?> getClass();
  public native int hashCode();
  public boolean equals(Object other) { return this == other; }
  public String toString() { return getClass().getName() + "@" + Integer.toHexString(hashCode()); }
}

public final class Class<T> {
  private Class() {}
  public native String getName();
  public native String getSimpleName();
  public native boolean isInstance(Object object);
  public native boolean isInterface();
  @SuppressWarnings("unchecked")
  public T cast(Object object) {
    if (object != null && !isInstance(object)) {
      throw new ClassCastException("Cannot cast " + object.getClass().getName() + " to " + getName());
    }
    return (T) object;
  }
  public String toString() { return (isInterface() ? "interface " : "class ") + getName(); }
}

public interface CharSequence {
  int length();
  char charAt(int index);
  String toString();
  CharSequence subSequence(int start, int end);
  default boolean isEmpty() { return length() == 0; }
}

public interface Comparable<T> {
  int compareTo(T other);
}

public interface Iterable<T> {
  Iterator<T> iterator();
  default void forEach(Consumer<? super T> action) {
    for (T item : this) {
      action.accept(item);
    }
  }
}

public interface Runnable {
  void run();
}

public interface AutoCloseable {
  void close() throws Exception;
}

public interface Cloneable {}

public final class String implements Comparable<String>, CharSequence {
  private String() {}

  // `new String(...)` calls one of these
  public static String $create() { return copy(""); }
  public static String $create(String text) { return copy(text); }
  public static String $create(char[] characters) { return fromCharacters(characters, 0, characters.length); }
  public static String $create(char[] characters, int offset, int count) { return fromCharacters(characters, offset, count); }
  public static String $create(StringBuilder builder) { return builder.toString(); }

  private static native String copy(String text);
  private static native String fromCharacters(char[] characters, int offset, int count);
  private static native String formatted(String format, Object[] arguments);

  // Used by the compiler for concatenations
  static String textOf(Object object) { return object == null ? "null" : object.toString(); }

  public native int length();
  public native char charAt(int index);
  public native int hashCode();
  public native boolean equals(Object other);
  public native boolean equalsIgnoreCase(String other);
  public native int compareTo(String other);
  public int compareToIgnoreCase(String other) {
    return toUpperCase().toLowerCase().compareTo(other.toUpperCase().toLowerCase());
  }
  public String toString() { return this; }
  public boolean isEmpty() { return length() == 0; }
  public boolean isBlank() { return strip().length() == 0; }
  public native int codePointAt(int index);

  private native String cut(int start, int end);
  public String substring(int start) { return cut(start, length()); }
  public String substring(int start, int end) { return cut(start, end); }
  public CharSequence subSequence(int start, int end) { return cut(start, end); }

  private native int find(String text, int start);
  private native int findLast(String text, int start);
  public int indexOf(String text) { return find(text, 0); }
  public int indexOf(String text, int start) { return find(text, start); }
  public int indexOf(int character) { return find(String.valueOf((char) character), 0); }
  public int indexOf(int character, int start) { return find(String.valueOf((char) character), start); }
  public int lastIndexOf(String text) { return findLast(text, length()); }
  public int lastIndexOf(String text, int start) { return findLast(text, start); }
  public int lastIndexOf(int character) { return findLast(String.valueOf((char) character), length()); }
  public int lastIndexOf(int character, int start) { return findLast(String.valueOf((char) character), start); }
  public boolean contains(CharSequence text) { return find(text.toString(), 0) >= 0; }
  public boolean startsWith(String prefix) { return startsWith(prefix, 0); }
  public native boolean startsWith(String prefix, int offset);
  public boolean endsWith(String suffix) { return startsWith(suffix, length() - suffix.length()); }

  private native String replaceText(String target, String replacement);
  public String replace(char target, char replacement) {
    return replaceText(String.valueOf(target), String.valueOf(replacement));
  }
  public String replace(CharSequence target, CharSequence replacement) {
    return replaceText(target.toString(), replacement.toString());
  }
  private static native String replaceExpression(String text, String expression, String replacement, boolean all);
  public String replaceAll(String expression, String replacement) {
    return replaceExpression(this, expression, replacement, true);
  }
  public String replaceFirst(String expression, String replacement) {
    return replaceExpression(this, expression, replacement, false);
  }
  public native boolean matches(String expression);
  private native String[] splitBy(String expression, int limit);
  public String[] split(String expression) { return splitBy(expression, 0); }
  public String[] split(String expression, int limit) { return splitBy(expression, limit); }

  public native String toUpperCase();
  public native String toLowerCase();
  public native String trim();
  public native String strip();
  public native String stripLeading();
  public native String stripTrailing();
  public native String repeat(int count);
  public native char[] toCharArray();
  public String concat(String other) { return this + other.toString(); }
  public String intern() { return internal(this); }
  private static native String internal(String text);
  public String formatted(Object... arguments) { return format(this, arguments); }

  public IntStream chars() {
    char[] characters = toCharArray();
    int[] values = new int[characters.length];
    for (int i = 0; i < values.length; i++) {
      values[i] = characters[i];
    }
    return IntStream.of(values);
  }
  public Stream<String> lines() {
    List<String> lines = new ArrayList<>();
    int start = 0;
    int length = length();
    while (start < length) {
      int end = find("\n", start);
      if (end < 0) {
        end = length;
      }
      lines.add(cut(start, end > start && charAt(end - 1) == '\r' ? end - 1 : end));
      start = end + 1;
    }
    return lines.stream();
  }

  public static String valueOf(Object object) { return object == null ? "null" : object.toString(); }
  public static String valueOf(char[] characters) { return fromCharacters(characters, 0, characters.length); }
  public static String copyValueOf(char[] characters) { return fromCharacters(characters, 0, characters.length); }
  public static String valueOf(boolean value) { return "" + value; }
  public static String valueOf(char value) { return "" + value; }
  public static String valueOf(int value) { return "" + value; }
  public static String valueOf(long value) { return "" + value; }
  public static String valueOf(float value) { return "" + value; }
  public static String valueOf(double value) { return "" + value; }

  public static String join(CharSequence separator, CharSequence... parts) {
    StringBuilder result = new StringBuilder();
    for (int i = 0; i < parts.length; i++) {
      if (i > 0) {
        result.append(separator);
      }
      result.append(parts[i]);
    }
    return result.toString();
  }
  public static String join(CharSequence separator, Iterable<? extends CharSequence> parts) {
    StringBuilder result = new StringBuilder();
    boolean isFirst = true;
    for (CharSequence part : parts) {
      if (!isFirst) {
        result.append(separator);
      }
      isFirst = false;
      result.append(part);
    }
    return result.toString();
  }

  public static String format(String format, Object... arguments) {
    if (arguments == null) {
      arguments = new Object[1];
    }
    // The native part knows numbers and texts, other objects have to be converted here
    Object[] values = new Object[arguments.length];
    for (int i = 0; i < values.length; i++) {
      Object value = arguments[i];
      values[i] = value == null || value instanceof Number || value instanceof Character || value instanceof Boolean
        ? value : value.toString();
    }
    return formatted(format, values);
  }
}

public final class StringBuilder implements CharSequence, Comparable<StringBuilder> {
  public StringBuilder() {}
  public StringBuilder(int capacity) {}
  public StringBuilder(String text) { add(text.toString()); }
  public StringBuilder(CharSequence text) { add(text.toString()); }

  private native void add(String text);
  private native void addCharacter(char value);
  public native int length();
  public native char charAt(int index);
  public native String toString();
  public native StringBuilder reverse();
  public native void setLength(int length);
  public native void setCharAt(int index, char value);
  private native void replaceRange(int start, int end, String text);

  public StringBuilder append(Object value) { add(value == null ? "null" : value.toString()); return this; }
  public StringBuilder append(String value) { add(value); return this; }
  public StringBuilder append(CharSequence value) { add(value == null ? "null" : value.toString()); return this; }
  public StringBuilder append(CharSequence value, int start, int end) {
    add(value.subSequence(start, end).toString());
    return this;
  }
  public StringBuilder append(char[] value) { add(String.valueOf(value)); return this; }
  public StringBuilder append(char value) { addCharacter(value); return this; }
  public StringBuilder append(boolean value) { add("" + value); return this; }
  public StringBuilder append(int value) { add("" + value); return this; }
  public StringBuilder append(long value) { add("" + value); return this; }
  public StringBuilder append(float value) { add("" + value); return this; }
  public StringBuilder append(double value) { add("" + value); return this; }
  public StringBuilder appendCodePoint(int value) { add(Character.toString(value)); return this; }

  private void checkOffset(int offset) {
    if (offset < 0 || offset > length()) {
      throw new StringIndexOutOfBoundsException("Range [" + offset + ", " + length() + ") out of bounds for length " + length());
    }
  }
  public StringBuilder insert(int offset, Object value) { return insert(offset, String.valueOf(value)); }
  public StringBuilder insert(int offset, String value) {
    checkOffset(offset);
    replaceRange(offset, offset, value == null ? "null" : value);
    return this;
  }
  public StringBuilder insert(int offset, char value) { return insert(offset, "" + value); }
  public StringBuilder insert(int offset, boolean value) { return insert(offset, "" + value); }
  public StringBuilder insert(int offset, int value) { return insert(offset, "" + value); }
  public StringBuilder insert(int offset, long value) { return insert(offset, "" + value); }
  public StringBuilder insert(int offset, double value) { return insert(offset, "" + value); }
  public StringBuilder delete(int start, int end) {
    int length = length();
    if (end > length) {
      end = length;
    }
    if (start < 0 || start > end) {
      throw new StringIndexOutOfBoundsException("Range [" + start + ", " + end + ") out of bounds for length " + length);
    }
    replaceRange(start, end, "");
    return this;
  }
  public StringBuilder deleteCharAt(int index) {
    if (index < 0 || index >= length()) {
      throw new StringIndexOutOfBoundsException("Index " + index + " out of bounds for length " + length());
    }
    replaceRange(index, index + 1, "");
    return this;
  }
  public StringBuilder replace(int start, int end, String text) {
    int length = length();
    if (end > length) {
      end = length;
    }
    if (start < 0 || start > end) {
      throw new StringIndexOutOfBoundsException("Range [" + start + ", " + end + ") out of bounds for length " + length);
    }
    replaceRange(start, end, text);
    return this;
  }
  public boolean isEmpty() { return length() == 0; }
  public int capacity() { return length() < 16 ? 16 : length(); }
  public void ensureCapacity(int capacity) {}
  public String substring(int start) { return toString().substring(start); }
  public String substring(int start, int end) { return toString().substring(start, end); }
  public CharSequence subSequence(int start, int end) { return toString().substring(start, end); }
  public int indexOf(String text) { return toString().indexOf(text); }
  public int indexOf(String text, int start) { return toString().indexOf(text, start); }
  public int lastIndexOf(String text) { return toString().lastIndexOf(text); }
  public int compareTo(StringBuilder other) { return toString().compareTo(other.toString()); }
}

public abstract class Number {
  public abstract int intValue();
  public abstract long longValue();
  public abstract float floatValue();
  public abstract double doubleValue();
  public byte byteValue() { return (byte) intValue(); }
  public short shortValue() { return (short) intValue(); }
}

public final class Boolean implements Comparable<Boolean> {
  public static final Boolean TRUE = true;
  public static final Boolean FALSE = false;
  private Boolean() {}
  public boolean booleanValue() { return (boolean) this; }
  public String toString() { return "" + (boolean) this; }
  public int hashCode() { return (boolean) this ? 1231 : 1237; }
  public boolean equals(Object other) { return other instanceof Boolean value && (boolean) value == (boolean) this; }
  public int compareTo(Boolean other) { return compare(this, other); }
  public static int compare(boolean x, boolean y) { return x == y ? 0 : x ? 1 : -1; }
  public static int hashCode(boolean value) { return value ? 1231 : 1237; }
  public static Boolean valueOf(boolean value) { return value; }
  public static Boolean valueOf(String text) { return parseBoolean(text); }
  public static boolean parseBoolean(String text) { return "true".equalsIgnoreCase(text); }
  public static String toString(boolean value) { return "" + value; }
  public static boolean logicalAnd(boolean x, boolean y) { return x & y; }
  public static boolean logicalOr(boolean x, boolean y) { return x | y; }
  public static boolean logicalXor(boolean x, boolean y) { return x ^ y; }
}

public final class Byte extends Number implements Comparable<Byte> {
  public static final byte MIN_VALUE = -128;
  public static final byte MAX_VALUE = 127;
  public static final int SIZE = 8;
  public static final int BYTES = 1;
  private Byte() {}
  public int intValue() { return (byte) this; }
  public long longValue() { return (byte) this; }
  public float floatValue() { return (byte) this; }
  public double doubleValue() { return (byte) this; }
  public byte byteValue() { return (byte) this; }
  public String toString() { return "" + (byte) this; }
  public int hashCode() { return (byte) this; }
  public boolean equals(Object other) { return other instanceof Byte value && (byte) value == (byte) this; }
  public int compareTo(Byte other) { return (byte) this - (byte) other; }
  public static int compare(byte x, byte y) { return x - y; }
  public static Byte valueOf(byte value) { return value; }
  public static byte parseByte(String text) {
    int value = Integer.parseInt(text);
    if (value < MIN_VALUE || value > MAX_VALUE) {
      throw new NumberFormatException("Value out of range. Value:\"" + text + "\" Radix:10");
    }
    return (byte) value;
  }
  public static String toString(byte value) { return "" + value; }
  public static int toUnsignedInt(byte value) { return value & 255; }
}

public final class Short extends Number implements Comparable<Short> {
  public static final short MIN_VALUE = -32768;
  public static final short MAX_VALUE = 32767;
  public static final int SIZE = 16;
  public static final int BYTES = 2;
  private Short() {}
  public int intValue() { return (short) this; }
  public long longValue() { return (short) this; }
  public float floatValue() { return (short) this; }
  public double doubleValue() { return (short) this; }
  public short shortValue() { return (short) this; }
  public String toString() { return "" + (short) this; }
  public int hashCode() { return (short) this; }
  public boolean equals(Object other) { return other instanceof Short value && (short) value == (short) this; }
  public int compareTo(Short other) { return (short) this - (short) other; }
  public static int compare(short x, short y) { return x - y; }
  public static Short valueOf(short value) { return value; }
  public static short parseShort(String text) {
    int value = Integer.parseInt(text);
    if (value < MIN_VALUE || value > MAX_VALUE) {
      throw new NumberFormatException("Value out of range. Value:\"" + text + "\" Radix:10");
    }
    return (short) value;
  }
  public static String toString(short value) { return "" + value; }
  public static int toUnsignedInt(short value) { return value & 65535; }
}

public final class Character implements Comparable<Character> {
  public static final char MIN_VALUE = '\u0000';
  public static final char MAX_VALUE = '\uffff';
  public static final int SIZE = 16;
  public static final int BYTES = 2;
  private Character() {}
  public char charValue() { return (char) this; }
  public String toString() { return "" + (char) this; }
  public int hashCode() { return (char) this; }
  public boolean equals(Object other) { return other instanceof Character value && (char) value == (char) this; }
  public int compareTo(Character other) { return (char) this - (char) other; }
  public static int compare(char x, char y) { return x - y; }
  public static int hashCode(char value) { return value; }
  public static Character valueOf(char value) { return value; }
  public static String toString(char value) { return "" + value; }
  public static native String toString(int codePoint);

  private static native int category(int codePoint);
  private static native int convertCase(int codePoint, boolean toUpper);
  public static boolean isDigit(int value) { return value < 128 ? value >= '0' && value <= '9' : category(value) == 2; }
  public static boolean isLetter(int value) {
    return value < 128 ? value >= 'a' && value <= 'z' || value >= 'A' && value <= 'Z' : (category(value) & 1) != 0;
  }
  public static boolean isLetterOrDigit(int value) { return isLetter(value) || isDigit(value); }
  public static boolean isAlphabetic(int value) { return isLetter(value); }
  public static boolean isUpperCase(int value) {
    return value < 128 ? value >= 'A' && value <= 'Z' : (category(value) & 4) != 0;
  }
  public static boolean isLowerCase(int value) {
    return value < 128 ? value >= 'a' && value <= 'z' : (category(value) & 8) != 0;
  }
  public static boolean isWhitespace(int value) {
    return value == ' ' || value >= 9 && value <= 13 || value >= 28 && value <= 31 || (value >= 128 && (category(value) & 16) != 0);
  }
  public static boolean isSpaceChar(char value) { return value == ' ' || value == 160 || value >= 128 && (category(value) & 16) != 0; }
  public static char toUpperCase(char value) { return (char) convertCase(value, true); }
  public static char toLowerCase(char value) { return (char) convertCase(value, false); }
  public static int toUpperCase(int value) { return convertCase(value, true); }
  public static int toLowerCase(int value) { return convertCase(value, false); }
  public static int getNumericValue(char value) { return digit(value, 36); }
  public static int digit(char value, int radix) {
    int result = value >= '0' && value <= '9' ? value - '0'
      : value >= 'a' && value <= 'z' ? value - 'a' + 10
      : value >= 'A' && value <= 'Z' ? value - 'A' + 10 : -1;
    return result < radix ? result : -1;
  }
  public static char forDigit(int digit, int radix) {
    if (digit < 0 || digit >= radix || radix < 2 || radix > 36) {
      return '\0';
    }
    return (char) (digit < 10 ? '0' + digit : 'a' + digit - 10);
  }
  public static int charCount(int codePoint) { return codePoint >= 65536 ? 2 : 1; }
}

public final class Integer extends Number implements Comparable<Integer> {
  public static final int MIN_VALUE = -2147483648;
  public static final int MAX_VALUE = 2147483647;
  public static final int SIZE = 32;
  public static final int BYTES = 4;
  private Integer() {}
  public int intValue() { return (int) this; }
  public long longValue() { return (int) this; }
  public float floatValue() { return (int) this; }
  public double doubleValue() { return (int) this; }
  public String toString() { return "" + (int) this; }
  public int hashCode() { return (int) this; }
  public boolean equals(Object other) { return other instanceof Integer value && (int) value == (int) this; }
  public int compareTo(Integer other) { return compare(this, other); }

  static native long parse(String text, int radix, boolean isLong);
  public static int parseInt(String text) { return (int) parse(text, 10, false); }
  public static int parseInt(String text, int radix) { return (int) parse(text, radix, false); }
  public static Integer valueOf(int value) { return value; }
  public static Integer valueOf(String text) { return parseInt(text); }
  public static Integer valueOf(String text, int radix) { return parseInt(text, radix); }
  public static String toString(int value) { return "" + value; }
  public static String toString(int value, int radix) { return Long.toString(value, radix); }
  public static String toBinaryString(int value) { return Long.unsignedText(value & 0xffffffffL, 2); }
  public static String toOctalString(int value) { return Long.unsignedText(value & 0xffffffffL, 8); }
  public static String toHexString(int value) { return Long.unsignedText(value & 0xffffffffL, 16); }
  public static int hashCode(int value) { return value; }
  public static int compare(int x, int y) { return x < y ? -1 : x == y ? 0 : 1; }
  public static int signum(int value) { return value > 0 ? 1 : value < 0 ? -1 : 0; }
  public static int sum(int x, int y) { return x + y; }
  public static int max(int x, int y) { return x >= y ? x : y; }
  public static int min(int x, int y) { return x <= y ? x : y; }
  public static int bitCount(int value) { return Long.bitCount(value & 0xffffffffL); }
  public static int reverse(int value) {
    int result = 0;
    for (int i = 0; i < 32; i++) {
      result = result << 1 | value >>> i & 1;
    }
    return result;
  }
  public static int numberOfLeadingZeros(int value) { return Long.numberOfLeadingZeros(value & 0xffffffffL) - 32; }
  public static int numberOfTrailingZeros(int value) { return value == 0 ? 32 : Long.numberOfTrailingZeros(value); }
  public static int highestOneBit(int value) { return value & (MIN_VALUE >>> numberOfLeadingZeros(value)); }
  public static int lowestOneBit(int value) { return value & -value; }
  public static int rotateLeft(int value, int count) { return value << count | value >>> -count; }
  public static int rotateRight(int value, int count) { return value >>> count | value << -count; }
  public static long toUnsignedLong(int value) { return value & 0xffffffffL; }
  public static int divideUnsigned(int x, int y) { return (int) (toUnsignedLong(x) / toUnsignedLong(y)); }
  public static int remainderUnsigned(int x, int y) { return (int) (toUnsignedLong(x) % toUnsignedLong(y)); }
}

public final class Long extends Number implements Comparable<Long> {
  public static final long MIN_VALUE = -9223372036854775808L;
  public static final long MAX_VALUE = 9223372036854775807L;
  public static final int SIZE = 64;
  public static final int BYTES = 8;
  private Long() {}
  public int intValue() { return (int) (long) this; }
  public long longValue() { return (long) this; }
  public float floatValue() { return (long) this; }
  public double doubleValue() { return (long) this; }
  public String toString() { return "" + (long) this; }
  public int hashCode() { return hashCode((long) this); }
  public boolean equals(Object other) { return other instanceof Long value && (long) value == (long) this; }
  public int compareTo(Long other) { return compare(this, other); }

  static native String unsignedText(long value, int radix);
  public static long parseLong(String text) { return Integer.parse(text, 10, true); }
  public static long parseLong(String text, int radix) { return Integer.parse(text, radix, true); }
  public static Long valueOf(long value) { return value; }
  public static Long valueOf(String text) { return parseLong(text); }
  public static String toString(long value) { return "" + value; }
  public static String toString(long value, int radix) {
    if (radix < 2 || radix > 36) {
      radix = 10;
    }
    return value < 0 ? "-" + unsignedText(-value, radix) : unsignedText(value, radix);
  }
  public static String toBinaryString(long value) { return unsignedText(value, 2); }
  public static String toOctalString(long value) { return unsignedText(value, 8); }
  public static String toHexString(long value) { return unsignedText(value, 16); }
  public static int hashCode(long value) { return (int) (value ^ value >>> 32); }
  public static int compare(long x, long y) { return x < y ? -1 : x == y ? 0 : 1; }
  public static int signum(long value) { return value > 0 ? 1 : value < 0 ? -1 : 0; }
  public static long sum(long x, long y) { return x + y; }
  public static long max(long x, long y) { return x >= y ? x : y; }
  public static long min(long x, long y) { return x <= y ? x : y; }
  public static native int bitCount(long value);
  public static native int numberOfLeadingZeros(long value);
  public static native int numberOfTrailingZeros(long value);
}

public final class Float extends Number implements Comparable<Float> {
  public static final float MAX_VALUE = 3.4028235e38f;
  public static final float MIN_VALUE = 1.4e-45f;
  public static final float POSITIVE_INFINITY = 1.0f / 0.0f;
  public static final float NEGATIVE_INFINITY = -1.0f / 0.0f;
  public static final float NaN = 0.0f / 0.0f;
  private Float() {}
  public int intValue() { return (int) (float) this; }
  public long longValue() { return (long) (float) this; }
  public float floatValue() { return (float) this; }
  public double doubleValue() { return (float) this; }
  public String toString() { return "" + (float) this; }
  public int hashCode() { return floatToIntBits((float) this); }
  public boolean equals(Object other) {
    return other instanceof Float value && floatToIntBits((float) value) == floatToIntBits((float) this);
  }
  public int compareTo(Float other) { return Double.compare((float) this, (float) other); }
  public boolean isNaN() { return isNaN((float) this); }
  public boolean isInfinite() { return isInfinite((float) this); }
  public static native int floatToIntBits(float value);
  public static int compare(float x, float y) { return Double.compare(x, y); }
  public static float parseFloat(String text) { return (float) Double.parseDouble(text); }
  public static Float valueOf(float value) { return value; }
  public static Float valueOf(String text) { return parseFloat(text); }
  public static String toString(float value) { return "" + value; }
  public static boolean isNaN(float value) { return value != value; }
  public static boolean isInfinite(float value) { return value == POSITIVE_INFINITY || value == NEGATIVE_INFINITY; }
  public static float sum(float x, float y) { return x + y; }
  public static float max(float x, float y) { return Math.max(x, y); }
  public static float min(float x, float y) { return Math.min(x, y); }
}

public final class Double extends Number implements Comparable<Double> {
  public static final double MAX_VALUE = 1.7976931348623157e308;
  public static final double MIN_VALUE = 4.9e-324;
  public static final double POSITIVE_INFINITY = 1.0 / 0.0;
  public static final double NEGATIVE_INFINITY = -1.0 / 0.0;
  public static final double NaN = 0.0 / 0.0;
  private Double() {}
  public int intValue() { return (int) (double) this; }
  public long longValue() { return (long) (double) this; }
  public float floatValue() { return (float) (double) this; }
  public double doubleValue() { return (double) this; }
  public String toString() { return "" + (double) this; }
  public int hashCode() { return hashCode((double) this); }
  public boolean equals(Object other) {
    return other instanceof Double value && doubleToLongBits((double) value) == doubleToLongBits((double) this);
  }
  public int compareTo(Double other) { return compare(this, other); }
  public boolean isNaN() { return isNaN((double) this); }
  public boolean isInfinite() { return isInfinite((double) this); }
  public static native long doubleToLongBits(double value);
  public static native double longBitsToDouble(long value);
  public static native double parseDouble(String text);
  public static int hashCode(double value) { return Long.hashCode(doubleToLongBits(value)); }
  public static int compare(double x, double y) {
    if (x < y) {
      return -1;
    }
    if (x > y) {
      return 1;
    }
    return Long.compare(doubleToLongBits(x), doubleToLongBits(y));
  }
  public static Double valueOf(double value) { return value; }
  public static Double valueOf(String text) { return parseDouble(text); }
  public static String toString(double value) { return "" + value; }
  public static boolean isNaN(double value) { return value != value; }
  public static boolean isInfinite(double value) { return value == POSITIVE_INFINITY || value == NEGATIVE_INFINITY; }
  public static boolean isFinite(double value) { return !isNaN(value) && !isInfinite(value); }
  public static double sum(double x, double y) { return x + y; }
  public static double max(double x, double y) { return Math.max(x, y); }
  public static double min(double x, double y) { return Math.min(x, y); }
}

public final class Math {
  public static final double PI = 3.141592653589793;
  public static final double E = 2.718281828459045;
  private Math() {}
  public static int abs(int value) { return value < 0 ? -value : value; }
  public static long abs(long value) { return value < 0 ? -value : value; }
  public static float abs(float value) { return value <= 0.0f ? 0.0f - value : value; }
  public static double abs(double value) { return value <= 0.0 ? 0.0 - value : value; }
  public static int max(int x, int y) { return x >= y ? x : y; }
  public static long max(long x, long y) { return x >= y ? x : y; }
  public static float max(float x, float y) { return (float) max((double) x, (double) y); }
  public static double max(double x, double y) {
    return x != x ? x : x == 0.0 && y == 0.0 ? (1 / x > 0 ? x : y) : x >= y ? x : y;
  }
  public static int min(int x, int y) { return x <= y ? x : y; }
  public static long min(long x, long y) { return x <= y ? x : y; }
  public static float min(float x, float y) { return (float) min((double) x, (double) y); }
  public static double min(double x, double y) {
    return x != x ? x : x == 0.0 && y == 0.0 ? (1 / x < 0 ? x : y) : x <= y ? x : y;
  }
  public static int clamp(long value, int low, int high) { return (int) min(high, max(value, low)); }
  public static double clamp(double value, double low, double high) { return min(high, max(value, low)); }
  public static native double sqrt(double value);
  public static double cbrt(double value) {
    double root = approximateCbrt(value);
    // One more step of Newton's method for the last bit
    return root == 0.0 || root - root != 0.0 ? root : root - (root * root * root - value) / (3 * root * root);
  }
  private static native double approximateCbrt(double value);
  public static native double pow(double base, double exponent);
  public static native double exp(double value);
  public static native double log(double value);
  public static native double log10(double value);
  public static native double sin(double value);
  public static native double cos(double value);
  public static native double tan(double value);
  public static native double asin(double value);
  public static native double acos(double value);
  public static native double atan(double value);
  public static native double atan2(double y, double x);
  public static native double sinh(double value);
  public static native double cosh(double value);
  public static native double tanh(double value);
  public static native double hypot(double x, double y);
  public static native double floor(double value);
  public static native double ceil(double value);
  public static native double rint(double value);
  public static double toRadians(double degrees) { return degrees * 0.017453292519943295; }
  public static double toDegrees(double radians) { return radians * 57.29577951308232; }
  public static long round(double value) {
    double low = floor(value);
    return (long) (value - low >= 0.5 ? low + 1 : low);
  }
  public static int round(float value) {
    double low = floor(value);
    return (int) (value - low >= 0.5 ? low + 1 : low);
  }
  public static double signum(double value) { return value > 0 ? 1.0 : value < 0 ? -1.0 : value; }
  public static native double random();

  public static int floorDiv(int x, int y) { return x / y - (x % y != 0 && (x ^ y) < 0 ? 1 : 0); }
  public static long floorDiv(long x, long y) { return x / y - (x % y != 0 && (x ^ y) < 0 ? 1 : 0); }
  public static int floorMod(int x, int y) { return x - floorDiv(x, y) * y; }
  public static int floorMod(long x, int y) { return (int) (x - floorDiv(x, y) * y); }
  public static long floorMod(long x, long y) { return x - floorDiv(x, y) * y; }
  public static int ceilDiv(int x, int y) { return -floorDiv(-x, y); }

  private static int checked(long value) {
    if (value != (int) value) {
      throw new ArithmeticException("integer overflow");
    }
    return (int) value;
  }
  public static int addExact(int x, int y) { return checked((long) x + y); }
  public static int subtractExact(int x, int y) { return checked((long) x - y); }
  public static int multiplyExact(int x, int y) { return checked((long) x * y); }
  public static int incrementExact(int x) { return checked((long) x + 1); }
  public static int decrementExact(int x) { return checked((long) x - 1); }
  public static int negateExact(int x) { return checked(-(long) x); }
  public static int toIntExact(long x) { return checked(x); }
  public static long addExact(long x, long y) {
    long result = x + y;
    if (((x ^ result) & (y ^ result)) < 0) {
      throw new ArithmeticException("long overflow");
    }
    return result;
  }
  public static long subtractExact(long x, long y) {
    long result = x - y;
    if (((x ^ y) & (x ^ result)) < 0) {
      throw new ArithmeticException("long overflow");
    }
    return result;
  }
  public static long multiplyExact(long x, long y) {
    long result = x * y;
    if (x != 0 && (result / x != y || x == -1 && y == Long.MIN_VALUE)) {
      throw new ArithmeticException("long overflow");
    }
    return result;
  }
}

public final class System {
  public static final PrintStream out = new PrintStream();
  public static final PrintStream err = new PrintStream();
  public static final InputStream in = new InputStream();
  private System() {}
  public static native long currentTimeMillis();
  public static native long nanoTime();
  public static native void exit(int status);
  private static native void copy(Object source, int sourceStart, Object target, int targetStart, int length);
  public static void arraycopy(Object source, int sourceStart, Object target, int targetStart, int length) {
    copy(source, sourceStart, target, targetStart, length);
  }
  public static native int identityHashCode(Object object);
  public static String lineSeparator() { return "\n"; }
  public static void gc() {}
}

public abstract class Enum<E> implements Comparable<E> {
  private String name;
  private int ordinal;
  public final String name() { return name; }
  public final int ordinal() { return ordinal; }
  public String toString() { return name; }
  public final int compareTo(E other) { return ordinal - ((Enum) other).ordinal; }
  public final boolean equals(Object other) { return this == other; }
  public final int hashCode() { return System.identityHashCode(this); }
  public final native Class<E> getDeclaringClass();

  // Used by valueOf() of all enums
  public static <T> T $find(T[] values, String name, String type) {
    if (name == null) {
      throw new NullPointerException("Name is null");
    }
    for (T value : values) {
      if (((Enum) (Object) value).name.equals(name)) {
        return value;
      }
    }
    throw new IllegalArgumentException("No enum constant " + type.replace('$', '.') + "." + name);
  }
}

public abstract class Record {}

public class Throwable {
  // The virtual machine uses these fields
  private String message;
  private Throwable cause;
  private int line;

  public Throwable() {}
  public Throwable(String message) { this.message = message; }
  public Throwable(String message, Throwable cause) {
    this.message = message;
    this.cause = cause;
  }
  public Throwable(Throwable cause) {
    this.message = cause == null ? null : cause.toString();
    this.cause = cause;
  }
  public String getMessage() { return message; }
  public String getLocalizedMessage() { return getMessage(); }
  public Throwable getCause() { return cause; }
  public Throwable initCause(Throwable cause) {
    this.cause = cause;
    return this;
  }
  public String toString() {
    String text = getLocalizedMessage();
    return text == null ? getClass().getName() : getClass().getName() + ": " + text;
  }
  public void printStackTrace() {
    System.err.println(this + "\n\tat line " + line);
    if (cause != null) {
      System.err.print("Caused by: ");
      cause.printStackTrace();
    }
  }
}

public class Exception extends Throwable {
  public Exception() {}
  public Exception(String message) { super(message); }
  public Exception(String message, Throwable cause) { super(message, cause); }
  public Exception(Throwable cause) { super(cause); }
}

public class RuntimeException extends Exception {
  public RuntimeException() {}
  public RuntimeException(String message) { super(message); }
  public RuntimeException(String message, Throwable cause) { super(message, cause); }
  public RuntimeException(Throwable cause) { super(cause); }
}

public class Error extends Throwable {
  public Error() {}
  public Error(String message) { super(message); }
  public Error(String message, Throwable cause) { super(message, cause); }
  public Error(Throwable cause) { super(cause); }
}

public class IllegalArgumentException extends RuntimeException {
  public IllegalArgumentException() {}
  public IllegalArgumentException(String message) { super(message); }
  public IllegalArgumentException(String message, Throwable cause) { super(message, cause); }
  public IllegalArgumentException(Throwable cause) { super(cause); }
}

public class IllegalStateException extends RuntimeException {
  public IllegalStateException() {}
  public IllegalStateException(String message) { super(message); }
  public IllegalStateException(String message, Throwable cause) { super(message, cause); }
  public IllegalStateException(Throwable cause) { super(cause); }
}

public class UnsupportedOperationException extends RuntimeException {
  public UnsupportedOperationException() {}
  public UnsupportedOperationException(String message) { super(message); }
  public UnsupportedOperationException(String message, Throwable cause) { super(message, cause); }
}

public class ArithmeticException extends RuntimeException {
  public ArithmeticException() {}
  public ArithmeticException(String message) { super(message); }
}

public class NullPointerException extends RuntimeException {
  public NullPointerException() {}
  public NullPointerException(String message) { super(message); }
}

public class ClassCastException extends RuntimeException {
  public ClassCastException() {}
  public ClassCastException(String message) { super(message); }
}

public class IndexOutOfBoundsException extends RuntimeException {
  public IndexOutOfBoundsException() {}
  public IndexOutOfBoundsException(String message) { super(message); }
  public IndexOutOfBoundsException(int index) { super("Index out of range: " + index); }
}

public class ArrayIndexOutOfBoundsException extends IndexOutOfBoundsException {
  public ArrayIndexOutOfBoundsException() {}
  public ArrayIndexOutOfBoundsException(String message) { super(message); }
  public ArrayIndexOutOfBoundsException(int index) { super("Array index out of range: " + index); }
}

public class StringIndexOutOfBoundsException extends IndexOutOfBoundsException {
  public StringIndexOutOfBoundsException() {}
  public StringIndexOutOfBoundsException(String message) { super(message); }
  public StringIndexOutOfBoundsException(int index) { super("String index out of range: " + index); }
}

public class NegativeArraySizeException extends RuntimeException {
  public NegativeArraySizeException() {}
  public NegativeArraySizeException(String message) { super(message); }
}

public class ArrayStoreException extends RuntimeException {
  public ArrayStoreException() {}
  public ArrayStoreException(String message) { super(message); }
}

public class NumberFormatException extends IllegalArgumentException {
  public NumberFormatException() {}
  public NumberFormatException(String message) { super(message); }
}

public class CloneNotSupportedException extends Exception {
  public CloneNotSupportedException() {}
  public CloneNotSupportedException(String message) { super(message); }
}

public class InterruptedException extends Exception {
  public InterruptedException() {}
  public InterruptedException(String message) { super(message); }
}

public class StackOverflowError extends Error {
  public StackOverflowError() {}
  public StackOverflowError(String message) { super(message); }
}

public class AssertionError extends Error {
  public AssertionError() {}
  public AssertionError(Object detail) { super(String.valueOf(detail)); }
  public AssertionError(String message, Throwable cause) { super(message, cause); }
}
