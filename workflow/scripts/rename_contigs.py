"""Copy an assembly to the canonical path, renaming contigs to carry the sample name.

Assemblers each name contigs their own way (`contig_1`, `NODE_1_length_...`,
`1`). Once genomes from several isolates are in one alignment, one BLAST database or
one phylogeny, a contig called `1` cannot be traced back to the isolate it came from.
The original header is kept as a description so nothing is lost.

Contigs are also sorted longest first and the short ones dropped: a 200 bp contig
carries no gene and inflates the contig count that assembly QC then reports.
"""

from pathlib import Path

from Bio import SeqIO

MIN_LENGTH = 200

src = Path(snakemake.input[0])
dest = Path(snakemake.output[0])
sample = snakemake.wildcards.sample
dest.parent.mkdir(parents=True, exist_ok=True)

records = sorted(SeqIO.parse(src, "fasta"), key=lambda r: len(r.seq), reverse=True)
kept, dropped = [], 0

for i, rec in enumerate(records, start=1):
    if len(rec.seq) < MIN_LENGTH:
        dropped += 1
        continue
    rec.description = f"len={len(rec.seq)} original={rec.id}"
    rec.id = f"{sample}_contig_{i}"
    rec.name = rec.id
    kept.append(rec)

if not kept:
    raise SystemExit(f"{sample}: assembly {src} has no contig of at least {MIN_LENGTH} bp")

SeqIO.write(kept, dest, "fasta")

total = sum(len(r.seq) for r in kept)
with open(snakemake.log[0], "w") as log:
    log.write(
        f"{sample}: wrote {len(kept)} contigs, {total} bp, "
        f"dropped {dropped} shorter than {MIN_LENGTH} bp\n"
    )
