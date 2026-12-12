"""Single-page HTML run report.

Only the sections whose stages were actually requested are rendered, so a run that
stopped at assembly QC does not produce a report full of empty tables.
"""

import csv
import html
from datetime import datetime, timezone
from pathlib import Path

params = snakemake.params
inputs = snakemake.input


def read_tsv(path):
    with open(path, newline="") as fh:
        return list(csv.DictReader(fh, delimiter="\t"))


def table(rows, columns=None, highlight_fail=True):
    if not rows:
        return "<p class='note'>No rows.</p>"
    columns = columns or list(rows[0].keys())
    head = "".join(f"<th>{html.escape(c)}</th>" for c in columns)
    body = []
    for r in rows:
        cls = " class='fail'" if highlight_fail and r.get("status") == "fail" else ""
        cells = "".join(f"<td>{html.escape(str(r.get(c, '')))}</td>" for c in columns)
        body.append(f"<tr{cls}>{cells}</tr>")
    return f"<table><thead><tr>{head}</tr></thead><tbody>{''.join(body)}</tbody></table>"


sections = []

platforms = {}
for name, meta in params.samples.items():
    platforms.setdefault(meta["platform"], []).append(name)
sections.append(
    "<h2>Samples</h2>"
    + table(
        [{"platform": p, "n": len(v), "samples": ", ".join(sorted(v))}
         for p, v in sorted(platforms.items())],
        ["platform", "n", "samples"],
        highlight_fail=False,
    )
)

if hasattr(inputs, "assembly_qc"):
    rows = read_tsv(inputs.assembly_qc)
    failed = [r for r in rows if r.get("status") == "fail"]
    sections.append(
        "<h2>Assembly QC</h2>"
        + f"<p class='note'>{len(rows)} assemblies, {len(failed)} flagged. "
        "Flags come from the thresholds in the config and are reported, not enforced.</p>"
        + table(rows, ["sample", "contigs", "total_length", "n50", "gc_percent",
                       "checkm2_completeness", "checkm2_contamination", "status", "flags"])
    )

if hasattr(inputs, "typing"):
    rows = read_tsv(inputs.typing)
    sections.append(
        "<h2>Typing</h2>"
        + table(rows, ["sample", "mlst_scheme", "sequence_type",
                       "n_plasmid_replicons", "plasmid_replicons"], highlight_fail=False)
    )

if hasattr(inputs, "amr"):
    rows = read_tsv(inputs.amr)
    if rows:
        cols = list(rows[0].keys())
        totals = {c: sum(int(r[c]) for r in rows) for c in cols[1:]}
        sections.append(
            "<h2>Resistance genes</h2>"
            + f"<p class='note'>{len(rows)} distinct genes. Counts per isolate: "
            + ", ".join(f"{k} = {v}" for k, v in totals.items())
            + "</p>"
            + table(rows, cols, highlight_fail=False)
        )

if hasattr(inputs, "snp_dists"):
    rows = read_tsv(inputs.snp_dists)
    sections.append(
        "<h2>Core-genome SNP distances</h2>"
        + "<p class='note'>Pairwise SNP counts after recombination removal with "
        "Gubbins. Distances from a recombination-filtered alignment are smaller "
        "than raw core SNP counts and are the ones to use for relatedness.</p>"
        + table(rows, highlight_fail=False)
    )

versions = read_tsv(inputs.versions)

doc = f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<title>{html.escape(str(params.run_id))} &middot; bacterial WGS report</title>
<style>
 body {{ font:14px/1.55 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;
        color:#1b1f24; max-width:1100px; margin:2.5rem auto; padding:0 1.5rem; }}
 h1 {{ font-size:1.5rem; margin:0 0 .2rem; }}
 h2 {{ font-size:.78rem; text-transform:uppercase; letter-spacing:.09em; color:#6b7280;
       border-bottom:1px solid #e5e7eb; padding-bottom:.4rem; margin:2.4rem 0 .9rem; }}
 .sub {{ color:#6b7280; margin:0 0 2rem; }}
 table {{ border-collapse:collapse; width:100%; font-size:13px; margin:.3rem 0 1rem; }}
 th,td {{ text-align:left; padding:.4rem .7rem; border-bottom:1px solid #e5e7eb; }}
 th {{ font-size:.7rem; text-transform:uppercase; letter-spacing:.06em; color:#6b7280; }}
 td:nth-child(n+2) {{ font-variant-numeric:tabular-nums; }}
 tr.fail td {{ background:#fef2f2; }}
 .note {{ color:#6b7280; font-size:12.5px; }}
 footer {{ margin-top:3rem; padding-top:1rem; border-top:1px solid #e5e7eb;
           color:#6b7280; font-size:12px; }}
</style></head><body>
<h1>Bacterial WGS report</h1>
<p class="sub">{html.escape(str(params.run_id))} &middot;
 {len(params.samples)} samples &middot; stages: {html.escape(", ".join(params.stages))}
 &middot; {datetime.now(timezone.utc).isoformat(timespec="seconds")}</p>
{"".join(sections)}
<h2>Software versions</h2>
{table(versions, highlight_fail=False)}
<footer>bacterial-genomics-pipelines {html.escape(str(params.pipeline_version))}.
 Every table on this page is also written as a TSV under <code>results/summary/</code>.</footer>
</body></html>
"""

Path(snakemake.output.html).write_text(doc, encoding="utf-8")
with open(snakemake.log[0], "w") as log:
    log.write(f"report written with {len(sections)} sections\n")
