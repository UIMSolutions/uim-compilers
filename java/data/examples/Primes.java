import java.util.ArrayList;
import java.util.List;

/** Finds prime numbers with the sieve of Eratosthenes. */
public class Primes {
  static List<Integer> primesUpTo(int limit) {
    boolean[] composite = new boolean[limit + 1];
    List<Integer> primes = new ArrayList<>();
    for (int number = 2; number <= limit; number++) {
      if (composite[number]) {
        continue;
      }
      primes.add(number);
      for (long multiple = (long) number * number; multiple <= limit; multiple += number) {
        composite[(int) multiple] = true;
      }
    }
    return primes;
  }

  public static void main(String[] args) {
    System.out.println(primesUpTo(50));
    List<Integer> primes = primesUpTo(100_000);
    System.out.printf("%,d primes up to 100,000, the largest is %d%n", primes.size(), primes.get(primes.size() - 1));
  }
}
