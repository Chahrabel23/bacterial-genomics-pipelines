import csv
import os
from pathlib import Path


def _abs(path):
    return str(Path(path).expanduser().resolve()) if path else ""


# ---------------------------------------------------------------------------
# Sample sheet
# ---------------------------------------------------------------------------

PLATFORMS = {"illumina", "nanopore", "hybrid"}


def read_samples(path):
    """Read and validate the sample sheet.

    Columns: sample, platform, fq1, fq2, long
      illumina  needs fq1 and fq2
      nanopore  needs long
      hybrid    needs all three

    Validation happens here rather than failing halfway through a run: a missing
    FASTQ path is cheap to catch now and expensive to discover after an assembly.
    """
    with open(path) as handle:
        rows = [r for r in csv.DictReader(handle, delimiter="\t") if r.get("sample")]
    if not rows:
        raise ValueError(f"Sample sheet {path} has no rows")

    needed = {"sample", "platform", "fq1", "fq2", "long"}
    missing = needed - set(rows[0].keys())
    if missing:
        raise ValueError(f"Sample sheet {path} is missing columns: {sorted(missing)}")

    table = {}
    for r in rows:
        name = r["sample"].strip()
        platform = r["platform"].strip().lower()
        if platform not in PLATFORMS:
            raise ValueError(
                f"Sample {name}: platform must be one of {sorted(PLATFORMS)}, got {r['platform']!r}"
            )
        if name in table:
            raise ValueError(f"Duplicated sample name: {name}")
        if os.sep in name or name[0] == ".":
            raise ValueError(
                f"Sample name {name!r} must not contain a path separator or start with a dot"
            )

        entry = {
            "platform": platform,
            "fq1": _abs(r["fq1"].strip()),
            "fq2": _abs(r["fq2"].strip()),
            "long": _abs(r["long"].strip()),
        }
        if platform in {"illumina", "hybrid"} and not (entry["fq1"] and entry["fq2"]):
            raise ValueError(f"Sample {name}: platform {platform} needs both fq1 and fq2")
        if platform in {"nanopore", "hybrid"} and not entry["long"]:
            raise ValueError(f"Sample {name}: platform {platform} needs a long-read file")
        table[name] = entry
    return table


SAMPLES = read_samples(config["samples"])
PARAMS = config.get("params", {})
REF = {k: _abs(v) for k, v in (config.get("reference") or {}).items()}
DB = {k: _abs(v) for k, v in (config.get("databases") or {}).items()}

ILLUMINA = sorted(s for s, v in SAMPLES.items() if v["platform"] == "illumina")
NANOPORE = sorted(s for s, v in SAMPLES.items() if v["platform"] == "nanopore")
HYBRID = sorted(s for s, v in SAMPLES.items() if v["platform"] == "hybrid")
ALL_SAMPLES = sorted(SAMPLES)

SHORT_READ = sorted(ILLUMINA + HYBRID)   # samples that have paired Illumina reads
LONG_READ = sorted(NANOPORE + HYBRID)    # samples that have long reads


wildcard_constraints:
    sample="|".join(re.escape(s) for s in ALL_SAMPLES) if ALL_SAMPLES else "^$",


# ---------------------------------------------------------------------------
# Targets
# ---------------------------------------------------------------------------
# The repository covers four jobs that share the same front half: assemble, check
# the assembly, annotate, type, and compare. Rather than four workflows that each
# re-implement assembly, the stages are selectable. `targets` in the config decides
# how far the run goes.

STAGES = ["assembly", "assembly_qc", "annotation", "typing", "phylogeny"]
REQUESTED = [t.strip().lower() for t in config.get("targets", STAGES)]

unknown = [t for t in REQUESTED if t not in STAGES]
if unknown:
    raise ValueError(f"Unknown target(s) {unknown}. Choose from {STAGES}")

if "phylogeny" in REQUESTED and not REF.get("fasta"):
    raise ValueError(
        "targets includes 'phylogeny' but reference.fasta is not set in the config. "
        "Core-genome SNP calling needs a reference genome."
    )
if "phylogeny" in REQUESTED and len(ALL_SAMPLES) < 3:
    raise ValueError(
        f"targets includes 'phylogeny' but the sample sheet has {len(ALL_SAMPLES)} sample(s). "
        "A core-genome alignment and tree need at least 3."
    )


def assembly_fasta(sample):
    """Canonical assembly path, whichever assembler produced it."""
    return f"results/assembly/{sample}/{sample}.fasta"


def assembler_output(wildcards):
    """Route a sample to the assembler that matches its platform."""
    platform = SAMPLES[wildcards.sample]["platform"]
    return {
        "illumina": f"results/assembly/short/{wildcards.sample}/assembly.fasta",
        "nanopore": f"results/assembly/long/{wildcards.sample}/assembly.fasta",
        "hybrid": f"results/assembly/hybrid/{wildcards.sample}/assembly.fasta",
    }[platform]


def quast_reads(wildcards):
    """QUAST uses whichever reads the sample actually has, for coverage."""
    s = SAMPLES[wildcards.sample]
    if s["platform"] == "nanopore":
        return {"long": f"results/reads/long/{wildcards.sample}.filtered.fastq.gz"}
    return {
        "r1": f"results/reads/short/{wildcards.sample}.R1.fastq.gz",
        "r2": f"results/reads/short/{wildcards.sample}.R2.fastq.gz",
    }


def wanted():
    """Final outputs for the stages this run asked for."""
    out = []
    if "assembly" in REQUESTED:
        out += [assembly_fasta(s) for s in ALL_SAMPLES]
    if "assembly_qc" in REQUESTED:
        out += ["results/summary/assembly_qc.tsv"]
        # Read-level QC is requested explicitly: nothing downstream consumes it, so
        # without this it would silently never run.
        out += [f"results/qc/fastqc/{s}" for s in SHORT_READ]
        out += [f"results/qc/nanoplot/{s}" for s in LONG_READ]
    if "annotation" in REQUESTED:
        out += [f"results/annotation/{s}/{s}.gff3" for s in ALL_SAMPLES]
    if "typing" in REQUESTED:
        out += ["results/summary/typing.tsv", "results/summary/amr.tsv"]
    if "phylogeny" in REQUESTED:
        out += [
            "results/phylogeny/core.aln",
            "results/phylogeny/snp_distances.tsv",
            "results/phylogeny/core.treefile",
        ]
    out += [
        "results/summary/report.html",
        "results/pipeline_info/software_versions.tsv",
        "results/pipeline_info/input_checksums.md5",
    ]
    return out


def long_reads_for_assembly(wildcards):
    """Host-depleted reads when a host genome is configured, otherwise filtered reads."""
    if DB.get("host_genome"):
        return f"results/reads/long/{wildcards.sample}.dehosted.fastq.gz"
    return f"results/reads/long/{wildcards.sample}.filtered.fastq.gz"


def report_inputs(wildcards):
    """Only ask for the summaries that the requested stages actually produce."""
    wanted_files = {"versions": "results/pipeline_info/software_versions.tsv"}
    if "assembly_qc" in REQUESTED:
        wanted_files["assembly_qc"] = "results/summary/assembly_qc.tsv"
    if "typing" in REQUESTED:
        wanted_files["typing"] = "results/summary/typing.tsv"
        wanted_files["amr"] = "results/summary/amr_matrix.tsv"
    if "phylogeny" in REQUESTED:
        wanted_files["snp_dists"] = "results/phylogeny/snp_distances.tsv"
    return wanted_files
