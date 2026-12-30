import dlang.*;

/** Uses parts of the standard library of D. */
public class Phobos {
  public static void main(String[] args) {
    System.out.println("sha256: " + Digests.sha256("Hello D"));
    System.out.println("base64: " + Codecs.encodeBase64(Codecs.toBytes("Hello D")));
    System.out.println("distance: " + Texts.levenshteinDistance("kitten", "sitting"));
    System.out.printf("gamma(5) = %.1f%n", SpecialMath.gamma(5));

    Date date = new Date(2024, 2, 28);
    for (int i = 0; i < 3; i++) {
      System.out.println(date.toISOExtString() + " " + date.dayOfWeek() + ", day " + date.dayOfYear());
      date.dayOfGregorianCal(date.dayOfGregorianCal() + 1);
    }
    System.out.println("months: " + new Date(2026, 12, 30).diffMonths(date));

    try {
      new Date(2023, 2, 29);
    } catch (DException error) {
      System.out.println(error.getMessage());
    }
  }
}
