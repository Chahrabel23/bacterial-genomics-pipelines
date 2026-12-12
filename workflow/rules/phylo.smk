# Core-genome SNP phylogeny: Snippy per isolate, snippy-core alignment, Gubbins to
# strip recombination, snp-sites to reduce to variable positions, snp-dists for the
# pairwise matrix and IQ-TREE for the tree.
#
# Recombination removal matters for the question this is usually asked for. Without
# it, a recombined region shared by two unrelated isolates pulls them together on the
# tree and inflates the apparent relatedness of an outbreak cluster.


rule snippy:
    input:
        assembly="results/assembly/{sample}/{sample}.fasta",
        reference=lambda w: REF["fasta"],
    output:
        aligned="results/phylogeny/snippy/{sample}/snps.aligned.fa",
        vcf="results/phylogeny/snippy/{sample}/snps.vcf",
    params:
        outdir="results/phylogeny/snippy/{sample}",
        extra=PARAMS.get("snippy", "--mincov 10 --minfrac 0.9"),
    threads: 4
    log:
        "logs/snippy/{sample}.log",
    conda:
        "../envs/phylo.yaml"
    shell:
        """
        snippy --outdir {params.outdir} --ref {input.reference} \
          --ctgs {input.assembly} --cpus {threads} --force \
          {params.extra} > {log} 2>&1
        """


rule snippy_core:
    input:
        snippy=expand("results/phylogeny/snippy/{sample}/snps.aligned.fa", sample=ALL_SAMPLES),
        reference=lambda w: REF["fasta"],
    output:
        full="results/phylogeny/core.full.aln",
        core="results/phylogeny/core.aln",
        txt="results/phylogeny/core.txt",
    params:
        dirs=lambda w: " ".join(f"results/phylogeny/snippy/{s}" for s in ALL_SAMPLES),
        prefix=lambda w, output: output.core[: -len(".aln")],
    log:
        "logs/snippy/core.log",
    conda:
        "../envs/phylo.yaml"
    shell:
        """
        snippy-core --ref {input.reference} --prefix {params.prefix} \
          {params.dirs} > {log} 2>&1
        """


rule gubbins:
    input:
        "results/phylogeny/core.full.aln",
    output:
        filtered="results/phylogeny/gubbins/core.filtered_polymorphic_sites.fasta",
        gff="results/phylogeny/gubbins/core.recombination_predictions.gff",
    params:
        outdir=lambda w, output: str(Path(output.filtered).parent),
        prefix="core",
        extra=PARAMS.get("gubbins", "--filter-percentage 25"),
    threads: 8
    log:
        "logs/gubbins/gubbins.log",
    conda:
        "../envs/phylo.yaml"
    shell:
        """
        mkdir -p {params.outdir}
        cd {params.outdir} && run_gubbins.py --prefix {params.prefix} \
          --threads {threads} {params.extra} ../../../{input} \
          > ../../../{log} 2>&1
        """


rule snp_sites:
    input:
        "results/phylogeny/gubbins/core.filtered_polymorphic_sites.fasta",
    output:
        "results/phylogeny/core.snps.aln",
    log:
        "logs/snp_sites/snp_sites.log",
    conda:
        "../envs/phylo.yaml"
    shell:
        "snp-sites -c {input} > {output} 2> {log}"


rule snp_dists:
    input:
        "results/phylogeny/core.snps.aln",
    output:
        "results/phylogeny/snp_distances.tsv",
    log:
        "logs/snp_dists/snp_dists.log",
    conda:
        "../envs/phylo.yaml"
    shell:
        "snp-dists -b {input} > {output} 2> {log}"


rule iqtree:
    input:
        "results/phylogeny/core.snps.aln",
    output:
        tree="results/phylogeny/core.treefile",
    params:
        prefix=lambda w, output: output.tree[: -len(".treefile")],
        model=PARAMS.get("iqtree_model", "GTR+G+ASC"),
        boot=PARAMS.get("iqtree_bootstrap", 1000),
    threads: 8
    log:
        "logs/iqtree/iqtree.log",
    conda:
        "../envs/phylo.yaml"
    shell:
        """
        iqtree -s {input} -m {params.model} -bb {params.boot} \
          -nt {threads} -pre {params.prefix} -redo > {log} 2>&1
        """
