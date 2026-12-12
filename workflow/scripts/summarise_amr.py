"""AMRFinderPlus output as a long table and a gene-presence matrix.

The matrix is the view a surveillance question needs: genes down the side, isolates
across the top. Hits below the identity cut-off are dropped from the matrix but kept
in the long table, so the filtering stays visible instead of silently losing a
borderline call.
"""

import csv
from collections import defaultdict

samples = list(snakemake.params.samples)
min_identity = float(snakemake.params.min_identity)

long_rows = []
present = defaultdict(set)
genes = set()
dropped = 0

for sample, path in zip(samples, snakemake.input.amr):
    with open(path) as fh:
        for row in csv.DictReader(fh, delimiter="\t"):
            gene = (row.get("Element symbol") or row.get("Gene symbol") or "").strip()
            if not gene:
                continue
            identity = row.get("% Identity to reference") or row.get(
                "% Identity to reference sequence"
            )
            try:
                identity = float(identity)
            except (TypeError, ValueError):
                identity = 0.0
            record = {
                "sample": sample,
                "gene": gene,
                "element_type": (row.get("Element type") or "").strip(),
                "subclass": (row.get("Subclass") or "").strip(),
                "class": (row.get("Class") or "").strip(),
                "identity": identity,
                "coverage": row.get("% Coverage of reference sequence", ""),
                "contig": row.get("Contig id", ""),
                "method": row.get("Method", ""),
                "passed_filter": identity >= min_identity,
            }
            long_rows.append(record)
            if identity >= min_identity:
                present[gene].add(sample)
                genes.add(gene)
            else:
                dropped += 1

with open(snakemake.output.long, "w", newline="") as fh:
    fields = [
        "sample", "gene", "element_type", "class", "subclass",
        "identity", "coverage", "contig", "method", "passed_filter",
    ]
    writer = csv.DictWriter(fh, fieldnames=fields, delimiter="\t", extrasaction="ignore")
    writer.writeheader()
    writer.writerows(long_rows)

with open(snakemake.output.matrix, "w", newline="") as fh:
    writer = csv.writer(fh, delimiter="\t")
    writer.writerow(["gene"] + samples)
    for gene in sorted(genes):
        writer.writerow([gene] + [1 if s in present[gene] else 0 for s in samples])

with open(snakemake.log[0], "w") as log:
    log.write(f"{len(long_rows)} hits across {len(samples)} isolates\n")
    log.write(f"{len(genes)} distinct genes at >= {min_identity}% identity\n")
    log.write(f"{dropped} hits below the identity cut-off, kept in amr.tsv only\n")
