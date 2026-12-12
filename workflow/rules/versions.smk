# Tool versions are read inside the same conda environment that runs the tool, so
# the report lists exactly what produced the results rather than what the config
# asked for.


rule versions_reads:
    output:
        "results/pipeline_info/versions/reads.tsv",
    log:
        "logs/versions/reads.log",
    conda:
        "../envs/reads.yaml"
    shell:
        """
        (printf "fastp\t%s\n" "$(fastp --version 2>&1 | cut -d' ' -f2)"
         printf "fastqc\t%s\n" "$(fastqc --version 2>&1 | cut -d' ' -f2)"
         printf "filtlong\t%s\n" "$(filtlong --version 2>&1 | cut -d' ' -f2)"
         printf "porechop\t%s\n" "$(porechop --version 2>&1)"
         printf "minimap2\t%s\n" "$(minimap2 --version 2>&1)"
         printf "samtools\t%s\n" "$(samtools --version | head -1 | cut -d' ' -f2)") > {output} 2> {log}
        """


rule versions_assembly:
    output:
        "results/pipeline_info/versions/assembly.tsv",
    log:
        "logs/versions/assembly.log",
    conda:
        "../envs/assembly.yaml"
    shell:
        """
        (printf "unicycler\t%s\n" "$(unicycler --version 2>&1 | cut -d' ' -f2)"
         printf "flye\t%s\n" "$(flye --version 2>&1)"
         printf "spades\t%s\n" "$(spades.py --version 2>&1 | cut -d' ' -f2)") > {output} 2> {log}
        """


rule versions_assembly_qc:
    output:
        "results/pipeline_info/versions/assembly_qc.tsv",
    log:
        "logs/versions/assembly_qc.log",
    conda:
        "../envs/assembly_qc.yaml"
    shell:
        """
        (printf "quast\t%s\n" "$(quast.py --version 2>&1 | grep -o 'v[0-9.]*' | head -1)"
         printf "busco\t%s\n" "$(busco --version 2>&1 | cut -d' ' -f2)"
         printf "checkm2\t%s\n" "$(checkm2 --version 2>&1)") > {output} 2> {log}
        """


rule versions_annotate:
    output:
        "results/pipeline_info/versions/annotate.tsv",
    log:
        "logs/versions/annotate.log",
    conda:
        "../envs/annotate.yaml"
    shell:
        """
        printf "bakta\t%s\n" "$(bakta --version 2>&1 | cut -d' ' -f2)" > {output} 2> {log}
        """


rule versions_typing:
    output:
        "results/pipeline_info/versions/typing.tsv",
    log:
        "logs/versions/typing.log",
    conda:
        "../envs/typing.yaml"
    shell:
        """
        (printf "mlst\t%s\n" "$(mlst --version 2>&1 | cut -d' ' -f2)"
         printf "amrfinderplus\t%s\n" "$(amrfinder --version 2>&1)"
         printf "abricate\t%s\n" "$(abricate --version 2>&1 | cut -d' ' -f2)") > {output} 2> {log}
        """


rule versions_phylo:
    output:
        "results/pipeline_info/versions/phylo.tsv",
    log:
        "logs/versions/phylo.log",
    conda:
        "../envs/phylo.yaml"
    shell:
        """
        (printf "snippy\t%s\n" "$(snippy --version 2>&1 | cut -d' ' -f2)"
         printf "gubbins\t%s\n" "$(run_gubbins.py --version 2>&1)"
         printf "snp-sites\t%s\n" "$(snp-sites -V 2>&1 | cut -d' ' -f2)"
         printf "snp-dists\t%s\n" "$(snp-dists -v 2>&1 | cut -d' ' -f2)"
         printf "iqtree\t%s\n" "$(iqtree --version 2>&1 | grep -o 'version [0-9.]*' | cut -d' ' -f2)") > {output} 2> {log}
        """
