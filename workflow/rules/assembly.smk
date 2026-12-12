# Three assembly routes, one canonical output.
#
# Each platform gets the assembler that suits it, and `finalise_assembly` copies the
# winner to results/assembly/{sample}/{sample}.fasta so every downstream rule has one
# path to depend on regardless of how the genome was produced.


rule unicycler_short:
    input:
        r1="results/reads/short/{sample}.R1.fastq.gz",
        r2="results/reads/short/{sample}.R2.fastq.gz",
    output:
        fasta="results/assembly/short/{sample}/assembly.fasta",
        gfa="results/assembly/short/{sample}/assembly.gfa",
    params:
        outdir="results/assembly/short/{sample}",
        extra=PARAMS.get("unicycler", ""),
    threads: 8
    log:
        "logs/unicycler/{sample}.log",
    conda:
        "../envs/assembly.yaml"
    shell:
        """
        unicycler -1 {input.r1} -2 {input.r2} -o {params.outdir} \
          --threads {threads} {params.extra} > {log} 2>&1
        """


rule flye_long:
    input:
        long_reads_for_assembly,
    output:
        fasta=temp("results/assembly/long/{sample}/flye/assembly.fasta"),
        info="results/assembly/long/{sample}/flye/assembly_info.txt",
    params:
        outdir="results/assembly/long/{sample}/flye",
        mode=PARAMS.get("flye_mode", "--nano-hq"),
        extra=PARAMS.get("flye", ""),
    threads: 8
    log:
        "logs/flye/{sample}.log",
    conda:
        "../envs/assembly.yaml"
    shell:
        """
        flye {params.mode} {input} --out-dir {params.outdir} \
          --threads {threads} {params.extra} > {log} 2>&1
        """


rule medaka_polish:
    """One round of Medaka. The model must match the basecaller that produced the reads.

    Medaka's own documentation is explicit that a mismatched model degrades the
    consensus, so the model is a required config value rather than a default that
    quietly does the wrong thing.
    """
    input:
        assembly="results/assembly/long/{sample}/flye/assembly.fasta",
        reads=long_reads_for_assembly,
    output:
        fasta="results/assembly/long/{sample}/assembly.fasta",
    params:
        outdir="results/assembly/long/{sample}/medaka",
        model=PARAMS.get("medaka_model", "r1041_e82_400bps_sup_v5.0.0"),
    threads: 8
    log:
        "logs/medaka/{sample}.log",
    conda:
        "../envs/medaka.yaml"
    shell:
        """
        medaka_consensus -i {input.reads} -d {input.assembly} \
          -o {params.outdir} -t {threads} -m {params.model} > {log} 2>&1
        cp {params.outdir}/consensus.fasta {output.fasta}
        """


rule unicycler_hybrid:
    input:
        r1="results/reads/short/{sample}.R1.fastq.gz",
        r2="results/reads/short/{sample}.R2.fastq.gz",
        long=long_reads_for_assembly,
    output:
        fasta=temp("results/assembly/hybrid/{sample}/unicycler/assembly.fasta"),
        gfa="results/assembly/hybrid/{sample}/unicycler/assembly.gfa",
    params:
        outdir="results/assembly/hybrid/{sample}/unicycler",
        extra=PARAMS.get("unicycler", ""),
    threads: 8
    log:
        "logs/unicycler_hybrid/{sample}.log",
    conda:
        "../envs/assembly.yaml"
    shell:
        """
        unicycler -1 {input.r1} -2 {input.r2} -l {input.long} \
          -o {params.outdir} --threads {threads} {params.extra} > {log} 2>&1
        """


rule polypolish:
    """Short-read polishing of a hybrid assembly.

    Polypolish is run before Pypolca because it fixes the errors that short-read
    alignment can see unambiguously, which leaves Pypolca a cleaner problem.
    """
    input:
        assembly="results/assembly/hybrid/{sample}/unicycler/assembly.fasta",
        r1="results/reads/short/{sample}.R1.fastq.gz",
        r2="results/reads/short/{sample}.R2.fastq.gz",
    output:
        temp("results/assembly/hybrid/{sample}/polypolish.fasta"),
    params:
        tmp="results/assembly/hybrid/{sample}/polypolish_tmp",
    threads: 8
    log:
        "logs/polypolish/{sample}.log",
    conda:
        "../envs/polish.yaml"
    shell:
        """
        mkdir -p {params.tmp}
        (bwa index {input.assembly}
         bwa mem -t {threads} -a {input.assembly} {input.r1} > {params.tmp}/r1.sam
         bwa mem -t {threads} -a {input.assembly} {input.r2} > {params.tmp}/r2.sam
         polypolish filter --in1 {params.tmp}/r1.sam --in2 {params.tmp}/r2.sam \
           --out1 {params.tmp}/f1.sam --out2 {params.tmp}/f2.sam
         polypolish polish {input.assembly} {params.tmp}/f1.sam {params.tmp}/f2.sam \
           > {output}) > {log} 2>&1
        rm -rf {params.tmp}
        """


rule pypolca:
    input:
        assembly="results/assembly/hybrid/{sample}/polypolish.fasta",
        r1="results/reads/short/{sample}.R1.fastq.gz",
        r2="results/reads/short/{sample}.R2.fastq.gz",
    output:
        "results/assembly/hybrid/{sample}/assembly.fasta",
    params:
        outdir="results/assembly/hybrid/{sample}/pypolca",
    threads: 8
    log:
        "logs/pypolca/{sample}.log",
    conda:
        "../envs/polish.yaml"
    shell:
        """
        pypolca run -a {input.assembly} -1 {input.r1} -2 {input.r2} \
          -t {threads} -o {params.outdir} --force > {log} 2>&1
        cp {params.outdir}/pypolca_corrected.fasta {output}
        """


rule finalise_assembly:
    """Copy the platform-specific assembly to the canonical path and rename contigs.

    Contigs are renamed to {sample}_contig_N. Assemblers each use their own naming,
    and once genomes from several samples end up in one alignment or one BLAST
    database, contig names that do not carry the sample are impossible to trace back.
    """
    input:
        assembler_output,
    output:
        "results/assembly/{sample}/{sample}.fasta",
    log:
        "logs/finalise_assembly/{sample}.log",
    conda:
        "../envs/python.yaml"
    script:
        "../scripts/rename_contigs.py"
