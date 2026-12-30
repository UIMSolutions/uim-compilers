import java.util.Arrays;
import java.util.Map;
import java.util.TreeMap;
import java.util.function.Function;
import java.util.stream.Collectors;

/** Counts words with streams and collectors. */
public class Words {
  private static final String TEXT = """
      The quick brown fox jumps over the lazy dog.
      The dog sleeps, and the fox runs away!
      """;

  public static void main(String[] args) {
    String[] words = TEXT.toLowerCase().split("[^a-z]+");

    Map<String, Long> counts = Arrays.stream(words)
        .collect(Collectors.groupingBy(Function.identity(), TreeMap::new, Collectors.counting()));
    counts.forEach((word, count) -> {
      if (count > 1) {
        System.out.println(word + ": " + "*".repeat(count.intValue()));
      }
    });

    Map<Integer, String> byLength = Arrays.stream(words)
        .distinct()
        .sorted()
        .collect(Collectors.groupingBy(String::length, TreeMap::new, Collectors.joining(", ")));
    byLength.forEach((length, list) -> System.out.println(length + " letters: " + list));
  }
}
