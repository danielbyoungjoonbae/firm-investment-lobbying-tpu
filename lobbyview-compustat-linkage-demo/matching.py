import pandas as pd
import math
import re
from collections import Counter, defaultdict

# --------------------------------------------------
# 1. Import datasets
# --------------------------------------------------

input_path = "outputs/name_inputs.csv"
output_path = "outputs/fuzzy_candidates.csv"

original = pd.read_csv(input_path, dtype={"gvkey": str})
exact = pd.read_csv(
    "outputs/exact_matches.csv",
    dtype={"gvkey_lobby": str, "gvkey_comp": str}
)

# --------------------------------------------------
# 2. Separate lobbying and Compustat firms
# --------------------------------------------------

lobbying = original[
    original["source"] == "Lobbying"
].copy()

compustat = original[
    original["source"] == "Compustat"
].copy()

# --------------------------------------------------
# 3. Remove exactly matched lobbying firms
# --------------------------------------------------

exact_names = set(
    exact["company_name_clean"].dropna().astype(str)
)

unmatched = lobbying[
    ~lobbying["company_name_clean"].isin(exact_names)
].copy()

unmatched = unmatched.dropna(
    subset=["company_name_clean"]
)

compustat = compustat.dropna(
    subset=["company_name_clean"]
).reset_index(drop=True)

# --------------------------------------------------
# 4. Tokenize company names
# --------------------------------------------------

def tokenize(name):
    return frozenset(
        re.findall(r"[A-Z0-9]+", str(name).upper())
    )

# Precompute token sets
compustat_tokens = [
    tokenize(name)
    for name in compustat["company_name_clean"]
]

# --------------------------------------------------
# 5. Calculate IDF weights ONCE
# --------------------------------------------------

# Use unique company names for document frequencies
unique_comp_names = compustat[
    "company_name_clean"
].astype(str).unique()

word_counts = Counter()

for name in unique_comp_names:
    word_counts.update(tokenize(name))

N = len(unique_comp_names)

idf_weights = {
    word: math.log((N + 1) / (count + 1)) + 1
    for word, count in word_counts.items()
}

# Weight for words not found in Compustat
default_weight = math.log(N + 1) + 1

def word_weight(word):
    return idf_weights.get(word, default_weight)

# --------------------------------------------------
# 6. Build inverted index
# --------------------------------------------------

# Each word maps to Compustat row indices
inverted_index = defaultdict(list)

for idx, words in enumerate(compustat_tokens):
    for word in words:
        inverted_index[word].append(idx)

# Precompute total IDF weight for each Compustat name
compustat_total_weights = [
    math.fsum(word_weight(w) for w in sorted(words))
    for words in compustat_tokens
]

# --------------------------------------------------
# 7. IDF-weighted Jaccard
# --------------------------------------------------

def weighted_similarity(
    words1, words2, total_weight1, total_weight2
):

    common = words1 & words2

    shared_weight = math.fsum(
        word_weight(w) for w in sorted(common)
    )

    union_weight = (
        total_weight1 + total_weight2 - shared_weight
    )

    if union_weight == 0:
        return 0

    return 100 * shared_weight / union_weight

# --------------------------------------------------
# 8. Match distinct lobbying names
# --------------------------------------------------

unique_lobby_names = unmatched[
    "company_name_clean"
].astype(str).unique()

match_lookup = {}

for i, name in enumerate(unique_lobby_names):

    words = tokenize(name)

    if not words:
        match_lookup[name] = []
        continue

    total_weight = math.fsum(
        word_weight(w) for w in sorted(words)
    )

    # Retrieve all Compustat firms sharing at least one word
    candidate_indices = set()

    for word in words:
        candidate_indices.update(
            inverted_index.get(word, [])
        )

    scored_candidates = []

    for idx in candidate_indices:

        score = weighted_similarity(
            words,
            compustat_tokens[idx],
            total_weight,
            compustat_total_weights[idx]
        )

        if score >= 50:
            scored_candidates.append((idx, score))

    # Rank by weighted Jaccard similarity
    scored_candidates.sort(
        key=lambda x: (-x[1], x[0])
    )

    # Retain top 5
    match_lookup[name] = scored_candidates[:5]

    # Progress indicator
    if (i + 1) % 1000 == 0:
        print(
            f"Processed {i + 1:,} / "
            f"{len(unique_lobby_names):,} unique lobbying names",
            flush=True
        )

# --------------------------------------------------
# 9. Construct results
# --------------------------------------------------

results = []

for _, firm in unmatched.iterrows():

    name = str(firm["company_name_clean"])

    candidates = match_lookup.get(name, [])

    for rank, (idx, score) in enumerate(
        candidates, start=1
    ):

        candidate = compustat.iloc[idx]

        results.append({
            "company_name_lobby": firm["company_name"],
            "gvkey_lobby": firm["gvkey"],
            "company_name_comp": candidate["company_name"],
            "gvkey_comp": candidate["gvkey"],
            "company_name_clean_lobby": name,
            "company_name_clean_comp": candidate["company_name_clean"],
            "similarity_score": round(score, 2),
            "rank": rank
        })

columns = [
    "company_name_lobby",
    "gvkey_lobby",
    "company_name_comp",
    "gvkey_comp",
    "company_name_clean_lobby",
    "company_name_clean_comp",
    "similarity_score",
    "rank"
]

weighted_matches = pd.DataFrame(
    results,
    columns=columns
)

# --------------------------------------------------
# 10. Export candidates
# --------------------------------------------------

weighted_matches.to_csv(output_path, index=False)

# --------------------------------------------------
# 11. Summary
# --------------------------------------------------

print(f"Total lobbying observations: {len(lobbying):,}")
print(f"Remaining after exact matching: {len(unmatched):,}")
print(f"Unique lobbying names processed: {len(unique_lobby_names):,}")
print(f"IDF candidate pairs: {len(weighted_matches):,}")
print(
    f"Unique lobbying gvkeys with candidates: "
    f"{weighted_matches['gvkey_lobby'].nunique():,}"
)
print("Matching complete.")
