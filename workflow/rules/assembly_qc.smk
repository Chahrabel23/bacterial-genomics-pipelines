# Assembly QC: contiguity (QUAST), single-copy gene completeness (BUSCO) and
# completeness/contamination against a lineage marker set (CheckM2).
#
# The three answer different questions and disagree usefully. QUAST says the assembly
# is contiguous, BUSCO says the genes are there, CheckM2 says whether two organisms
# were assembled into one bin. A genome can look excellent on N50 and still be a
# mixed culture.


rule quast:
    input:
        unpack(quast_reads),
        assembly="results/assembly/{sample}/{sample}.fasta",
    output:
        report="results/qc/quast/{sample}/report.tsv",
    params:
        outdir="results/qc/quast/{sample}",
        reads=lambda w, input: (
            f"--nanopore {input.long}"
            if SAMPLES[w.sample]["platform"] == "nanopore"
            else f"--pe1 {input.r1} --pe2 {input.r2}"
        ),
    threads: 4
    log:
        "logs/quast/{sample}.log",
    conda:
        "../envs/assembly_qc.yaml"
    shell:
        """
        quast.py {input.assembly} -o {params.outdir} --threads {threads} \
          {params.reads} > {log} 2>&1
        """


rule busco:
    input:
        "results/assembly/{sample}/{sample}.fasta",
    output:
        summary="results/qc/busco/{sample}/short_summary.txt",
    params:
        outdir="results/qc/busco/{sample}",
        lineage=PARAMS.get("busco_lineage", "bacteria_odb10"),
        download_path=lambda w: DB.get("busco", "resources/busco_downloads"),
    threads: 8
    log:
        "logs/busco/{sample}.log",
    conda:
        "../envs/assembly_qc.yaml"
    shell:
        """
        busco --in {input} --out_path $(dirname {params.outdir}) \
          --out $(basename {params.outdir}) --mode genome \
          --lineage_dataset {params.lineage} --cpu {threads} \
          --download_path {params.download_path} --force > {log} 2>&1
        cp {params.outdir}/short_summary.*.txt {output.summary}
        """


rule checkm2:
    input:
        assemblies=expand("results/assembly/{sample}/{sample}.fasta", sample=ALL_SAMPLES),
        db=lambda w: DB["checkm2"],
    output:
        report="results/qc/checkm2/quality_report.tsv",
    params:
        outdir=lambda w, output: str(Path(output.report).parent),
    threads: 8
    log:
        "logs/checkm2/checkm2.log",
    conda:
        "../envs/assembly_qc.yaml"
    shell:
        """
        checkm2 predict --input {input.assemblies} --output-directory {params.outdir} \
          --threads {threads} --database_path {input.db} --force > {log} 2>&1
        """


rule summarise_assembly_qc:
    """One table per run: contiguity, completeness and contamination side by side.

    Thresholds in the config decide which genomes are flagged. They are reported
    rather than enforced, because a draft that fails a threshold is still evidence
    of something and the curator should see why it failed.
    """
    input:
        quast=expand("results/qc/quast/{sample}/report.tsv", sample=ALL_SAMPLES),
        busco=expand("results/qc/busco/{sample}/short_summary.txt", sample=ALL_SAMPLES),
        checkm2="results/qc/checkm2/quality_report.tsv",
    output:
        tsv="results/summary/assembly_qc.tsv",
    params:
        samples=ALL_SAMPLES,
        thresholds=PARAMS.get("qc_thresholds", {}),
    log:
        "logs/summary/assembly_qc.log",
    conda:
        "../envs/python.yaml"
    script:
        "../scripts/summarise_assembly_qc.py"
