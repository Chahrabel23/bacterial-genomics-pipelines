"""MLST sequence types and plasmid replicons, one row per isolate."""

import csv
from pathlib import Path

samples = list(snakemake.params.samples)
rows = []

for sample, mlst_path, plasmid_path in zip(
    samples, snakemake.input.mlst, snakemake.input.plasmid
):
    # mlst writes: file, scheme, ST, then allele calls
    scheme = st = ""
    alleles = []
    text = Path(mlst_path).read_text().strip()
    if text:
        parts = text.split("\n")[0].split("\t")
        if len(parts) >= 3:
            scheme, st = parts[1], parts[2]
            alleles = parts[3:]

    # abricate writes a header line then one row per hit
    replicons = []
    with open(plasmid_path) as fh:
        for row in csv.DictReader(fh, delimiter="\t"):
            gene = row.get("GENE") or row.get("#GENE") or ""
            if gene:
                replicons.append(gene)

    rows.append(
        {
            "sample": sample,
            "mlst_scheme": scheme,
            "sequence_type": st,
            "alleles": " ".join(alleles),
            "n_plasmid_replicons": len(replicons),
            "plasmid_replicons": ";".join(sorted(set(replicons))),
        }
    )

with open(snakemake.output[0], "w", newline="") as fh:
    writer = csv.DictWriter(fh, fieldnames=list(rows[0].keys()), delimiter="\t")
    writer.writeheader()
    writer.writerows(rows)

with open(snakemake.log[0], "w") as log:
    log.write(f"{len(rows)} isolates typed\n")
    types = [r["sequence_type"] for r in rows if r["sequence_type"] not in ("", "-")]
    log.write(f"distinct sequence types: {len(set(types))}\n")
