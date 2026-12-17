import csv
import re

input_file = "issue_text.csv"
output_file = "outputs/issue_text_clean.csv"

# UUID pattern identifying the beginning of each new observation
uuid_pattern = re.compile(
    r'^[\"\']?'
    r'[0-9a-fA-F]{8}-'
    r'[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{12}'
)

EXPECTED_COLS = 5

# ------------------------------------------------------------
# 1. Read raw file
# ------------------------------------------------------------

with open(
    input_file,
    "r",
    encoding="utf-8",
    newline=""
) as fin:
    raw_lines = fin.readlines()


# ------------------------------------------------------------
# 2. Separate header from observations
# ------------------------------------------------------------

header_line = raw_lines[0]

records = []
current_record = []

for line in raw_lines[1:]:

    # A UUID at the beginning means a new observation starts
    if uuid_pattern.match(line.strip()):

        if current_record:
            records.append("".join(current_record))

        current_record = [line]

    else:
        # Continuation of previous observation
        current_record.append(line)

# Add final observation
if current_record:
    records.append("".join(current_record))


print("Number of logical records found:", len(records))


# ------------------------------------------------------------
# 3. Parse header
# ------------------------------------------------------------

header = next(csv.reader([header_line]))

print("Header:", header)
print("Number of columns:", len(header))


# ------------------------------------------------------------
# 4. Clean each record
# ------------------------------------------------------------

clean_rows = []
bad_rows = []

for i, record in enumerate(records, start=2):

    # First try normal CSV parsing
    try:
        parsed = list(
            csv.reader(
                [record],
                strict=False
            )
        )

        if len(parsed) == 1:
            row = parsed[0]
        else:
            row = []

    except csv.Error:
        row = []

    # --------------------------------------------------------
    # If malformed quoting prevents normal parsing,
    # fall back to splitting only the first 4 commas.
    #
    # This works because there are 5 variables and issue_text
    # is the final variable, so commas inside issue_text remain.
    # --------------------------------------------------------

    if len(row) != EXPECTED_COLS:

        cleaned_record = record.replace("\r", " ").replace("\n", " ")

        parts = cleaned_record.split(",", EXPECTED_COLS - 1)

        if len(parts) == EXPECTED_COLS:
            row = parts
        else:
            bad_rows.append((i, record))
            continue

    # --------------------------------------------------------
    # Clean individual fields
    # --------------------------------------------------------

    cleaned_row = []

    for value in row:

        # Replace embedded newlines/tabs with spaces
        value = value.replace("\r", " ")
        value = value.replace("\n", " ")
        value = value.replace("\t", " ")

        # Collapse repeated whitespace
        value = re.sub(r"\s+", " ", value)

        # Strip surrounding whitespace
        value = value.strip()

        # Remove stray surrounding quotation marks
        # csv.writer will add proper quoting back later
        if len(value) >= 2 and value.startswith('"') and value.endswith('"'):
            value = value[1:-1]

        cleaned_row.append(value)

    clean_rows.append(cleaned_row)


# ------------------------------------------------------------
# 5. Write clean standardized CSV
# ------------------------------------------------------------

with open(
    output_file,
    "w",
    encoding="utf-8",
    newline=""
) as fout:

    writer = csv.writer(
        fout,
        delimiter=",",
        quotechar='"',
        quoting=csv.QUOTE_MINIMAL,
        lineterminator="\n"
    )

    writer.writerow(header)

    for row in clean_rows:
        writer.writerow(row)


# ------------------------------------------------------------
# 6. Diagnostics
# ------------------------------------------------------------

print()
print("Finished.")
print("Clean observations:", len(clean_rows))
print("Unrecoverable observations:", len(bad_rows))
print("Output file:", output_file)

if bad_rows:
    print("\nFirst few unrecoverable records:")

    for rownum, text in bad_rows[:10]:
        print("\nRecord:", rownum)
        print(text[:500])
