#!/usr/bin/env python3
"""Generate a tiny synthetic dataset so the workflow can be exercised without real data.

Three isolates are simulated from one small ancestral genome, one per platform, with
a handful of SNPs between them so a core-genome alignment and a tree have something
to resolve. Everything is seeded, so the same command produces the same data.

This is for testing that the workflow runs and the DAG resolves. The genome is far
too small and too simple for the biology to mean anything, and the assemblies it
produces are not meant to be looked at.

    python test/make_test_data.py --outdir test/data
"""

from __future__ import annotations

import argparse
import gzip
import random
from pathlib import Path

GENOME_LEN = 60_000
READ_LEN = 150
SHORT_DEPTH = 30
LONG_DEPTH = 20
LONG_MEAN = 6_000


def random_genome(rng: random.Random, length: int) -> str:
    return "".join(rng.choice("ACGT") for _ in range(length))


def mutate(seq: str, rng: random.Random, n_snps: int) -> str:
    bases = list(seq)
    for pos in rng.sample(range(len(bases)), n_snps):
        bases[pos] = rng.choice([b for b in "ACGT" if b != bases[pos]])
    return "".join(bases)


def revcomp(seq: str) -> str:
    return seq.translate(str.maketrans("ACGT", "TGCA"))[::-1]


def write_fasta(path: Path, name: str, seq: str, width: int = 70) -> None:
    with path.open("w") as fh:
        fh.write(f">{name}\n")
        for i in range(0, len(seq), width):
            fh.write(seq[i : i + width] + "\n")


def short_reads(seq: str, rng: random.Random, depth: int, err: float = 0.001):
    """Paired-end reads with a simple uniform error model."""
    n_pairs = (len(seq) * depth) // (READ_LEN * 2)
    for i in range(n_pairs):
        insert = rng.randint(300, 500)
        if insert >= len(seq):
            continue
        start = rng.randint(0, len(seq) - insert)
        frag = seq[start : start + insert]
        r1, r2 = frag[:READ_LEN], revcomp(frag[-READ_LEN:])
        yield f"pair{i}", add_errors(r1, rng, err), add_errors(r2, rng, err)


def add_errors(read: str, rng: random.Random, rate: float) -> str:
    if rate <= 0:
        return read
    bases = list(read)
    for j in range(len(bases)):
        if rng.random() < rate:
            bases[j] = rng.choice([b for b in "ACGT" if b != bases[j]])
    return "".join(bases)


def long_reads(seq: str, rng: random.Random, depth: int, err: float = 0.03):
    n = max(1, (len(seq) * depth) // LONG_MEAN)
    for i in range(n):
        length = max(1000, min(len(seq), int(rng.gauss(LONG_MEAN, LONG_MEAN / 3))))
        start = rng.randint(0, max(0, len(seq) - length))
        read = seq[start : start + length]
        if rng.random() < 0.5:
            read = revcomp(read)
        yield f"read{i}", add_errors(read, rng, err)


def write_fastq(path: Path, records, qual: str) -> None:
    with gzip.open(path, "wt") as fh:
        for name, seq in records:
            fh.write(f"@{name}\n{seq}\n+\n{qual * len(seq)}\n")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--outdir", type=Path, default=Path("test/data"))
    ap.add_argument("--seed", type=int, default=20261212)
    args = ap.parse_args()

    rng = random.Random(args.seed)
    args.outdir.mkdir(parents=True, exist_ok=True)

    ancestor = random_genome(rng, GENOME_LEN)
    write_fasta(args.outdir / "reference.fasta", "test_reference", ancestor)

    # ISO001 and ISO002 are close relatives, ISO003 is the outgroup, so the tree has
    # a topology to recover rather than three equidistant tips.
    genomes = {
        "ISO001": mutate(ancestor, rng, 25),
        "ISO002": mutate(ancestor, rng, 30),
        "ISO003": mutate(ancestor, rng, 400),
    }

    for sample, genome in genomes.items():
        write_fasta(args.outdir / f"{sample}.truth.fasta", sample, genome)

    # ISO001 Illumina, ISO002 Nanopore, ISO003 hybrid: one of each platform route.
    pairs = list(short_reads(genomes["ISO001"], rng, SHORT_DEPTH))
    write_fastq(args.outdir / "ISO001_R1.fastq.gz", ((n, r1) for n, r1, _ in pairs), "I")
    write_fastq(args.outdir / "ISO001_R2.fastq.gz", ((n, r2) for n, _, r2 in pairs), "I")

    write_fastq(
        args.outdir / "ISO002.fastq.gz", long_reads(genomes["ISO002"], rng, LONG_DEPTH), "5"
    )

    pairs3 = list(short_reads(genomes["ISO003"], rng, SHORT_DEPTH))
    write_fastq(args.outdir / "ISO003_R1.fastq.gz", ((n, r1) for n, r1, _ in pairs3), "I")
    write_fastq(args.outdir / "ISO003_R2.fastq.gz", ((n, r2) for n, _, r2 in pairs3), "I")
    write_fastq(
        args.outdir / "ISO003.fastq.gz", long_reads(genomes["ISO003"], rng, LONG_DEPTH), "5"
    )

    root = args.outdir.resolve()
    sheet = args.outdir / "samples_test.tsv"
    with sheet.open("w") as fh:
        fh.write("sample\tplatform\tfq1\tfq2\tlong\n")
        fh.write(f"ISO001\tillumina\t{root}/ISO001_R1.fastq.gz\t{root}/ISO001_R2.fastq.gz\t\n")
        fh.write(f"ISO002\tnanopore\t\t\t{root}/ISO002.fastq.gz\n")
        fh.write(
            f"ISO003\thybrid\t{root}/ISO003_R1.fastq.gz\t{root}/ISO003_R2.fastq.gz\t"
            f"{root}/ISO003.fastq.gz\n"
        )

    print(f"wrote test data to {root}")
    print(f"  reference.fasta          {GENOME_LEN} bp")
    for sample, genome in genomes.items():
        diffs = sum(1 for a, b in zip(ancestor, genome) if a != b)
        print(f"  {sample}.truth.fasta      {diffs} SNPs from the reference")
    print(f"  sample sheet             {sheet}")


if __name__ == "__main__":
    main()
