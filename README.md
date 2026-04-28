# SCD Effect Size Calculator — Shinylive Mirror

A serverless, statically-hosted mirror of the
[SCD Effect Size Calculator](https://jepusto.shinyapps.io/SCD-effect-sizes/).

## Local development

Requires R ≥ 4.3 and the `shinylive` R package.

```bash
Rscript build.R
Rscript -e "httpuv::runStaticServer('docs', port = 8000)"
# then open http://localhost:8000
```