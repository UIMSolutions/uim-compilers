text = """the quick brown fox jumps over the lazy dog
the dog sleeps and the fox runs"""

counts = {}
for word in text.split():
    counts[word] = counts.get(word, 0) + 1

for word, count in sorted(counts.items(), key=lambda item: (-item[1], item[0]))[:5]:
    print(f"{word:<6} {'#' * count} {count}")

lengths = {len(word) for word in counts}
print("Word lengths:", sorted(lengths))
print("Longest:", max(counts, key=len))
