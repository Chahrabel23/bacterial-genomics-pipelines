# Annotation, sequence typing and resistance determinants.


rule bakta:
    input:
        assembly="results/assembly/{sample}/{sample}.fasta",
        db=lambda w: DB["bakta"],
    output:
        gff="results/annotation/{sample}/{sample}.gff3",
        faa="results/annotation/{sample}/{sample}.faa",
        tsv="results/annotation/{sample}/{sample}.tsv",
    params:
        outdir="results/annotation/{sample}",
        genus=PARAMS.get("genus", ""),
        species=PARAMS.get("species", ""),
        extra=PARAMS.get("bakta", "--keep-contig-headers"),
    threads: 8
    log:
        "logs/bakta/{sample}.log",
    conda:
        "../envs/annotate.yaml"
    shell:
        """
        bakta --db {input.db} --output {params.outdir} --prefix {wildcards.sample} \
          --threads {threads} --force {params.extra} \
          $([ -n "{params.genus}" ] && echo "--genus {params.genus}") \
          $([ -n "{params.species}" ] && echo "--species {params.species}") \
          {input.assembly} > {log} 2>&1
        """


rule mlst:
    input:
        "results/assembly/{sample}/{sample}.fasta",
    output:
        "results/typing/mlst/{sample}.tsv",
    params:
        scheme=lambda w: f"--scheme {PARAMS['mlst_scheme']}" if PARAMS.get("mlst_scheme") else "",
    log:
        "logs/mlst/{sample}.log",
    conda:
        "../envs/typing.yaml"
    shell:
        "mlst {params.scheme} {input} > {output} 2> {log}"


rule amrfinder:
    """AMRFinderPlus on the annotated proteins plus the nucleotide assembly.

    Running both together lets AMRFinder report point mutations as well as acquired
    genes. --organism is what enables the point-mutation screen, so it is worth
    setting in the config whenever the species is known.
    """
    input:
        assembly="results/assembly/{sample}/{sample}.fasta",
        faa="results/annotation/{sample}/{sample}.faa",
        gff="results/annotation/{sample}/{sample}.gff3",
    output:
        "results/typing/amrfinder/{sample}.tsv",
    params:
        organism=lambda w: (
            f"--organism {PARAMS['amrfinder_organism']}" if PARAMS.get("amrfinder_organism") else ""
        ),
        db=lambda w: f"--database {DB['amrfinder']}" if DB.get("amrfinder") else "",
    threads: 4
    log:
        "logs/amrfinder/{sample}.log",
    conda:
        "../envs/typing.yaml"
    shell:
        """
        amrfinder --nucleotide {input.assembly} --protein {input.faa} \
          --gff {input.gff} --annotation_format bakta --plus \
          --threads {threads} {params.organism} {params.db} \
          --name {wildcards.sample} > {output} 2> {log}
        """


rule abricate_plasmidfinder:
    input:
        "results/assembly/{sample}/{sample}.fasta",
    output:
        "results/typing/plasmidfinder/{sample}.tsv",
    params:
        minid=PARAMS.get("plasmidfinder_minid", 95),
        mincov=PARAMS.get("plasmidfinder_mincov", 60),
    log:
        "logs/plasmidfinder/{sample}.log",
    conda:
        "../envs/typing.yaml"
    shell:
        """
        abricate --db plasmidfinder --minid {params.minid} --mincov {params.mincov} \
          {input} > {output} 2> {log}
        """


rule summarise_typing:
    input:
        mlst=expand("results/typing/mlst/{sample}.tsv", sample=ALL_SAMPLES),
        plasmid=expand("results/typing/plasmidfinder/{sample}.tsv", sample=ALL_SAMPLES),
    output:
        "results/summary/typing.tsv",
    params:
        samples=ALL_SAMPLES,
    log:
        "logs/summary/typing.log",
    conda:
        "../envs/python.yaml"
    script:
        "../scripts/summarise_typing.py"


rule summarise_amr:
    """Wide gene-presence matrix across isolates, which is what a surveillance
    question actually needs: which genes, in which isolates, at what identity."""
    input:
        amr=expand("results/typing/amrfinder/{sample}.tsv", sample=ALL_SAMPLES),
    output:
        long="results/summary/amr.tsv",
        matrix="results/summary/amr_matrix.tsv",
    params:
        samples=ALL_SAMPLES,
        min_identity=PARAMS.get("amr_min_identity", 90),
    log:
        "logs/summary/amr.log",
    conda:
        "../envs/python.yaml"
    script:
        "../scripts/summarise_amr.py"
