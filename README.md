# bacterial-genomics-pipelines

Bacterial whole-genome sequencing at the University of Bern (Institute of Veterinary
Bacteriology and Institute for Infectious Diseases), from reads to assemblies,
annotation, typing and a core-genome phylogeny.

The repository holds two things:

- **`workflow/`** — a Snakemake workflow that runs the whole chain reproducibly, with one
  conda environment per tool, a sample sheet it validates before starting, and a run
  report. This is the thing to use.
- **the numbered script folders** — the individual bash scripts the workflow was built
  from. They are kept because they are what I actually reach for when I want one tool on
  one folder of files, and because each one names the exact tool version it was written
  against.

## The workflow

```
FASTQ ─► trimmed reads ─► assembly ─► assembly QC ─► annotation
                                   ├─► MLST / AMR / plasmids
                                   └─► core SNP alignment ─► tree
```

Illumina, Nanopore and hybrid input take three different assembly routes that converge on
one canonical assembly path, so everything downstream is written once rather than three
times.

```bash
python test/make_test_data.py --outdir test/data      # synthetic 3-isolate dataset
snakemake --configfile test/config_test.yaml --use-conda --cores 8 -n   # dry run
snakemake --use-conda --cores 16                       # a real run, using config/config.yaml
```

### Stages

How far a run goes is set by `targets` in the config. Each stage implies the ones before
it, which is why this is one workflow rather than four that each re-implement assembly.

| Stage | What runs | Main output |
|---|---|---|
| `assembly` | fastp or Porechop/Filtlong, then Unicycler (short), Flye + Medaka (long) or Unicycler + Polypolish + Pypolca (hybrid) | `results/assembly/{sample}/{sample}.fasta` |
| `assembly_qc` | FastQC, NanoPlot, QUAST, BUSCO, CheckM2 | `results/summary/assembly_qc.tsv` |
| `annotation` | Bakta | `results/annotation/{sample}/` |
| `typing` | MLST, AMRFinderPlus, PlasmidFinder | `results/summary/typing.tsv`, `amr_matrix.tsv` |
| `phylogeny` | Snippy, snippy-core, Gubbins, snp-sites, snp-dists, IQ-TREE | `results/phylogeny/core.treefile`, `snp_distances.tsv` |

```bash
# assemble and check, nothing else
snakemake --use-conda --cores 16 --config targets='["assembly","assembly_qc"]'
```

### Some choices worth knowing about

**Contigs are renamed to `{sample}_contig_N`.** Assemblers each name contigs their own
way, and once several isolates are in one alignment or one BLAST database a contig called
`1` cannot be traced back. The original header is kept in the description.

**Recombination is removed before the tree.** Gubbins runs between the core alignment and
IQ-TREE. Without it a recombined region shared by two unrelated isolates pulls them
together and makes an outbreak cluster look tighter than it is.

**QC thresholds flag, they do not filter.** A genome over the contig limit or the
contamination limit is reported with the reason in `results/summary/assembly_qc.tsv` and
left in. Dropping it silently is how a mixed culture becomes someone else's problem.

**Tool versions are read inside the conda environment that ran the tool**, not from the
config, so `results/pipeline_info/software_versions.tsv` records what actually produced
the results.

**The sample sheet is validated before anything starts.** A Nanopore row with no long-read
file, a duplicated sample name or an unknown platform stops the run immediately rather
than after an hour of assembly.

### Databases

Bakta and CheckM2 need databases downloaded separately; set the paths in `config/config.yaml`.
BUSCO downloads its lineage on first use. AMRFinderPlus ships its own database. A host
genome is optional and only used to remove host long reads before assembly.

### How far this has been tested

The workflow is **validated by dry run, not executed end to end here**: Snakemake lints
clean, the full DAG resolves to 59 jobs across the three assembly routes, the stage
selection works, and the sample-sheet validation rejects bad input. The tools themselves
(Flye, Bakta, CheckM2, AMRFinderPlus and the rest) need their conda environments and
databases, which is a real run on a real machine. `test/make_test_data.py` builds a
synthetic three-isolate dataset with a known SNP topology for that purpose.

## The scripts

Each script works on a folder of input files, runs one tool per sample and writes one
output folder per sample. The tool version is in the header of each script. They run on
Linux with one conda environment per tool, on a workstation or on the UBELIX SLURM cluster.

### 01_read_qc
| Script | Tool | Purpose |
|---|---|---|
| `fastqc.sh` | FastQC 0.12.1 | Read quality report (Illumina) |
| `trimmomatic.sh` | Trimmomatic 0.39 | Adapter and quality trimming (Illumina) |
| `porechop.sh` | Porechop 0.2.4 | Adapter removal (Nanopore) |
| `filtlong.sh` | Filtlong 0.2.1 | Length and quality filtering (long reads) |
| `host_decontamination.sh` | minimap2 2.30, samtools 1.22.1 | Removal of host reads from Nanopore data |

### 02_assembly
| Script | Tool | Purpose |
|---|---|---|
| `unicycler_spades.sh` | Unicycler 0.5.1, SPAdes 4.2.0 | Short-read and hybrid assembly |
| `hybrid_assembly_pipeline.sh` | Unicycler, Polypolish 0.6.0, Pypolca 0.3.1 | Hybrid assembly followed by one round of polishing |
| `longread_assembly_pipeline.sh` | Flye 2.9.6, Racon 1.5.0, Medaka 2.1.0 | Long-read assembly and polishing |

### 03_assembly_qc
| Script | Tool | Purpose |
|---|---|---|
| `quast.sh` | QUAST 5.3.0 | Assembly metrics and coverage with Illumina reads |
| `quast_nanopore.sh` | QUAST 5.3.0 | Same, with Nanopore reads |
| `busco.sh` | BUSCO 6.0.0 | Gene completeness |
| `checkm.sh` | CheckM 1.2.4 | Completeness and contamination |

### 04_annotation
| Script | Tool | Purpose |
|---|---|---|
| `bakta.sh` | Bakta 1.11.3 | Genome annotation |
| `prokka.sh` | Prokka 1.14.6 | Genome annotation (alternative) |

### 05_typing_amr
| Script | Tool | Purpose |
|---|---|---|
| `mlst.sh` | MLST (CGE) 2.0.9 | Sequence typing |
| `amrfinder.sh` | AMRFinderPlus 4.0.24 | Resistance genes and point mutations |
| `resfinder.sh` | ResFinder 4.7.2 | Acquired resistance genes, PointFinder, DisinFinder |
| `plasmidfinder.sh` | PlasmidFinder 2.1.6 | Plasmid replicons |
| `blast.sh` | BLAST 2.16.0 | Searches against a local plasmid database (PLSDB) |

### 06_comparative_genomics
| Script | Tool | Purpose |
|---|---|---|
| `snippy_reads.sh` | Snippy 4.6.0 | SNP calling from reads against a reference |
| `snippy_contigs.sh` | Snippy 4.6.0 | SNP calling from assemblies against a reference |
| `snippy_core-genome.sh` | snippy-core, Gubbins 3.4, snp-sites 2.5.1, snp-dists 0.8.2, IQ-TREE 3.0.1 | Core-genome alignment, recombination removal, SNP distance matrix and ML tree |
| `syri.sh` | SyRI 1.7.1 | Synteny and structural rearrangements between two genomes |

### Running a script

1. Create the conda environment named at the top of the script (for example `bakta_env`,
   `snippy_env`, `amrfinder_env`).
2. Download the databases and point the scripts at them:
   ```bash
   cp config/databases.example.sh config/databases.sh   # then edit DB_DIR
   source config/databases.sh
   ```
3. Put the input files in the folder named at the top of the script (for example `INPUT/`),
   check the thread count, and run it:
   ```bash
   bash 04_annotation/bakta.sh
   ```

The two assembly scripts (`hybrid_assembly_pipeline.sh`, `longread_assembly_pipeline.sh`)
call step scripts from a `Pipeline_scripts/` folder in the working directory
(`unicycler_step.sh` or `flye_assembly_step.sh`, then `polishing_step.sh`). Those step
scripts are not in this repository; the Snakemake workflow covers the same ground.

## Layout

```
workflow/
  Snakefile              stage selection and the final targets
  rules/                 common, reads, assembly, assembly_qc, typing, phylo, report, versions
  envs/                  one conda environment per tool group
  scripts/               contig renaming, the summary tables, the HTML report
config/
  config.yaml            paths, databases, parameters, QC thresholds
  samples.tsv            sample sheet template
  databases.example.sh   database paths for the bash scripts
test/
  make_test_data.py      synthetic 3-isolate dataset with a known topology
  config_test.yaml       configuration for that dataset
01_read_qc/ … 06_comparative_genomics/
                         the standalone bash scripts
```

## Where these scripts were used

- Complete genomes from hybrid short- and long-read assemblies, including *Paenimyroides ceti*
  MC-ZM-24 with a new subclass B1 metallo-β-lactamase (J Glob Antimicrob Resist, 2026)
- Description of *Macrococcus animalis* sp. nov. and *Macrococcus equi* sp. nov. (Int J Syst Evol Microbiol, 2025)
- Clonal dissemination of methicillin-resistant Staphylococcaceae between sheep farms (J Glob Antimicrob Resist, 2025)

Full publication list on [PubMed](https://pubmed.ncbi.nlm.nih.gov/?term=chahrazed+belhout).

## Related repositories

- [somatic-tn](https://github.com/Chahrabel23/somatic-tn): tumour-normal somatic variant pipeline for NGS panels (Snakemake)
- [microbiome-16S-analysis](https://github.com/Chahrabel23/microbiome-16S-analysis): 16S rRNA analysis in R (DADA2, phyloseq, DESeq2)

## Licence

MIT
