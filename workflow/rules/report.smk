# Run report and traceability.


rule report:
    input:
        unpack(report_inputs),
    output:
        html="results/summary/report.html",
    params:
        run_id=config.get("run_id", "run"),
        samples=SAMPLES,
        stages=REQUESTED,
        pipeline_version=PIPELINE_VERSION,
    log:
        "logs/summary/report.log",
    conda:
        "../envs/python.yaml"
    script:
        "../scripts/report.py"


rule input_checksums:
    """MD5 of every input FASTQ, so a result can be tied to the exact reads."""
    output:
        "results/pipeline_info/input_checksums.md5",
    params:
        files=lambda w: sorted(
            {p for s in SAMPLES.values() for p in (s["fq1"], s["fq2"], s["long"]) if p}
        ),
    log:
        "logs/pipeline_info/checksums.log",
    conda:
        "../envs/base.yaml"
    shell:
        """
        : > {output}
        for f in {params.files}; do
          if [ -f "$f" ]; then md5sum "$f" >> {output}; else echo "MISSING  $f" >> {output}; fi
        done 2> {log}
        """


rule software_versions:
    input:
        expand(
            "results/pipeline_info/versions/{env}.tsv",
            env=["reads", "assembly", "assembly_qc", "annotate", "typing", "phylo"],
        ),
    output:
        "results/pipeline_info/software_versions.tsv",
    log:
        "logs/pipeline_info/versions.log",
    conda:
        "../envs/base.yaml"
    shell:
        """
        (printf "tool\\tversion\\n"; cat {input} | sort -u) > {output} 2> {log}
        """
