# Read QC and trimming. Short reads go through fastp, long reads through
# Porechop and Filtlong, with optional host removal before assembly.


rule fastp:
    input:
        r1=lambda w: SAMPLES[w.sample]["fq1"],
        r2=lambda w: SAMPLES[w.sample]["fq2"],
    output:
        r1="results/reads/short/{sample}.R1.fastq.gz",
        r2="results/reads/short/{sample}.R2.fastq.gz",
        html="results/qc/fastp/{sample}.fastp.html",
        json="results/qc/fastp/{sample}.fastp.json",
    params:
        extra=PARAMS.get("fastp", "--detect_adapter_for_pe --length_required 50"),
    threads: 4
    log:
        "logs/fastp/{sample}.log",
    conda:
        "../envs/reads.yaml"
    shell:
        """
        fastp --in1 {input.r1} --in2 {input.r2} \
          --out1 {output.r1} --out2 {output.r2} \
          --html {output.html} --json {output.json} \
          --thread {threads} {params.extra} > {log} 2>&1
        """


rule fastqc:
    input:
        r1="results/reads/short/{sample}.R1.fastq.gz",
        r2="results/reads/short/{sample}.R2.fastq.gz",
    output:
        directory("results/qc/fastqc/{sample}"),
    threads: 2
    log:
        "logs/fastqc/{sample}.log",
    conda:
        "../envs/reads.yaml"
    shell:
        """
        mkdir -p {output}
        fastqc --threads {threads} --outdir {output} {input.r1} {input.r2} > {log} 2>&1
        """


rule porechop:
    input:
        lambda w: SAMPLES[w.sample]["long"],
    output:
        temp("results/reads/long/{sample}.chopped.fastq.gz"),
    threads: 4
    log:
        "logs/porechop/{sample}.log",
    conda:
        "../envs/reads.yaml"
    shell:
        "porechop --input {input} --output {output} --threads {threads} > {log} 2>&1"


rule filtlong:
    input:
        "results/reads/long/{sample}.chopped.fastq.gz",
    output:
        "results/reads/long/{sample}.filtered.fastq.gz",
    params:
        # Keeping the longest and highest-identity 500 Mbp is roughly 100x for a
        # 5 Mbp genome. Assemblers do better with less, better data than with all of it.
        extra=PARAMS.get("filtlong", "--min_length 1000 --keep_percent 90 --target_bases 500000000"),
    log:
        "logs/filtlong/{sample}.log",
    conda:
        "../envs/reads.yaml"
    shell:
        "filtlong {params.extra} {input} 2> {log} | gzip > {output}"


rule nanoplot:
    input:
        "results/reads/long/{sample}.filtered.fastq.gz",
    output:
        directory("results/qc/nanoplot/{sample}"),
    threads: 2
    log:
        "logs/nanoplot/{sample}.log",
    conda:
        "../envs/reads.yaml"
    shell:
        """
        NanoPlot --fastq {input} --outdir {output} --threads {threads} \
          --prefix {wildcards.sample}_ --tsv_stats > {log} 2>&1
        """


rule host_decontamination:
    """Map long reads to a host genome and keep what does not align.

    Only used when databases.host_genome is set. For animal and clinical samples the
    host fraction can dominate the run, and leaving it in both slows assembly and
    produces host contigs that look like contamination later.
    """
    input:
        reads="results/reads/long/{sample}.filtered.fastq.gz",
        host=lambda w: DB["host_genome"],
    output:
        "results/reads/long/{sample}.dehosted.fastq.gz",
    threads: 8
    log:
        "logs/host_decontamination/{sample}.log",
    conda:
        "../envs/reads.yaml"
    shell:
        """
        (minimap2 -ax map-ont -t {threads} {input.host} {input.reads} \
          | samtools fastq -n -f 4 - \
          | gzip > {output}) 2> {log}
        """
