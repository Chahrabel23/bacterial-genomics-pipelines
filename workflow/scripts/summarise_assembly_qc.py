"""Collect QUAST, BUSCO and CheckM2 into one table, one row per isolate.

The three tools answer different questions and are kept side by side on purpose. An
assembly can have an excellent N50 and still be two organisms in one bin, which only
CheckM2's contamination figure shows. Thresholds from the config are applied as flags
rather than filters: a genome that fails is still reported, with the reason.
"""

import csv
import re
from pathlib import Path

samples = list(snakemake.params.samples)
thresholds = dict(snakemake.params.thresholds or {})

MAX_CONTIGS = thresholds.get("max_contigs", 500)
MIN_N50 = thresholds.get("min_n50", 20000)
MIN_COMPLETENESS = thresholds.get("min_completeness", 90.0)
MAX_CONTAMINATION = thresholds.get("max_contamination", 5.0)


def read_quast(path):
    """QUAST's report.tsv is metric-per-row, two columns."""
    out = {}
    with open(path) as fh:
        for row in csv.reader(fh, delimiter="\t"):
            if len(row) >= 2:
                out[row[0].strip()] = row[1].strip()
    return out


def read_busco(path):
    """Pull the C/S/D/F/M line out of the BUSCO short summary."""
    text = Path(path).read_text()
    m = re.search(r"C:([\d.]+)%\[S:([\d.]+)%,D:([\d.]+)%\],F:([\d.]+)%,M:([\d.]+)%", text)
    if not m:
        return {}
    return {
        "busco_complete": float(m.group(1)),
        "busco_single": float(m.group(2)),
        "busco_duplicated": float(m.group(3)),
        "busco_fragmented": float(m.group(4)),
        "busco_missing": float(m.group(5)),
    }


def read_checkm2(path):
    out = {}
    with open(path) as fh:
        for row in csv.DictReader(fh, delimiter="\t"):
            name = row.get("Name") or row.get("name") or ""
            out[name] = row
    return out


def num(value, default=0.0):
    try:
        return float(str(value).replace(",", ""))
    except (TypeError, ValueError):
        return default


checkm = read_checkm2(snakemake.input.checkm2)

rows = []
for sample, quast_path, busco_path in zip(samples, snakemake.input.quast, snakemake.input.busco):
    q = read_quast(quast_path)
    b = read_busco(busco_path)
    # CheckM2 keys on the assembly file name, which may or may not carry the extension.
    c = checkm.get(sample) or checkm.get(f"{sample}.fasta") or {}

    contigs = int(num(q.get("# contigs", 0)))
    n50 = int(num(q.get("N50", 0)))
    total = int(num(q.get("Total length", 0)))
    completeness = num(c.get("Completeness"), num(b.get("busco_complete"), 0.0))
    contamination = num(c.get("Contamination"), 0.0)

    flags = []
    if contigs > MAX_CONTIGS:
        flags.append(f"contigs>{MAX_CONTIGS}")
    if n50 < MIN_N50:
        flags.append(f"n50<{MIN_N50}")
    if completeness < MIN_COMPLETENESS:
        flags.append(f"completeness<{MIN_COMPLETENESS}")
    if contamination > MAX_CONTAMINATION:
        flags.append(f"contamination>{MAX_CONTAMINATION}")

    rows.append(
        {
            "sample": sample,
            "contigs": contigs,
            "total_length": total,
            "largest_contig": int(num(q.get("Largest contig", 0))),
            "n50": n50,
            "gc_percent": num(q.get("GC (%)"), 0.0),
            "coverage": q.get("Avg. coverage depth", ""),
            "busco_complete": b.get("busco_complete", ""),
            "busco_duplicated": b.get("busco_duplicated", ""),
            "checkm2_completeness": c.get("Completeness", ""),
            "checkm2_contamination": c.get("Contamination", ""),
            "status": "fail" if flags else "pass",
            "flags": ";".join(flags),
        }
    )

columns = list(rows[0].keys())
with open(snakemake.output.tsv, "w", newline="") as fh:
    writer = csv.DictWriter(fh, fieldnames=columns, delimiter="\t")
    writer.writeheader()
    writer.writerows(rows)

failed = [r["sample"] for r in rows if r["status"] == "fail"]
with open(snakemake.log[0], "w") as log:
    log.write(f"{len(rows)} assemblies summarised, {len(failed)} flagged\n")
    for r in rows:
        if r["flags"]:
            log.write(f"  {r['sample']}: {r['flags']}\n")
