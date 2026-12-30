def primes():
    """All prime numbers, one after the other."""
    found = []
    candidate = 2
    while True:
        if all(candidate % prime for prime in found if prime * prime <= candidate):
            found.append(candidate)
            yield candidate
        candidate += 1


for index, prime in enumerate(primes(), start=1):
    print(prime, end="\n" if index % 10 == 0 else " ")
    if index == 30:
        break
