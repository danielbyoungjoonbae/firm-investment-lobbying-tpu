import pandas as pd

# 1. Import dataset
input_path = "outputs/name_inputs.csv"
output_path = "outputs/exact_matches.csv"

df = pd.read_csv(input_path, dtype={"gvkey": str})

# 2. Separate lobbying and Compustat firms
lobbying = df[df["source"] == "Lobbying"].copy()
compustat = df[df["source"] == "Compustat"].copy()

# 3. Exact matching on standardized company names
matches = lobbying.dropna(subset=["company_name_clean"]).merge(
    compustat.dropna(subset=["company_name_clean"]),
    on="company_name_clean",
    how="inner",
    suffixes=("_lobby", "_comp")
)

# 4. Select relevant variables
matches = matches[
    [
        "company_name_lobby",
        "gvkey_lobby",
        "company_name_comp",
        "gvkey_comp",
        "company_name_clean"
    ]
]

# 5. Export exact matches
matches.to_csv(output_path, index=False)

# 6. Summary
print(f"Total lobbying firms: {len(lobbying)}")
print(f"Total Compustat firms: {len(compustat)}")
print(f"Exact matched pairs: {len(matches)}")
print(f"Unique lobbying firms matched: {matches['gvkey_lobby'].nunique()}")
print(f"Unmatched lobbying firms: {len(lobbying) - matches['gvkey_lobby'].nunique()}")
