# SCD Effect Size Calculator — Shinylive Mirror

A serverless, statically-hosted mirror of the
[SCD Effect Size Calculator](https://jepusto.shinyapps.io/SCD-effect-sizes/)
by James E. Pustejovsky et al., built with [Shinylive](https://shinylive.io/).

**Live site:** _(fill in once GitHub Pages is enabled)_

## How it works

This repository **does not contain the app's source code**. It contains only
a single build script that:

1. Fetches the latest app source from
   [jepusto/SingleCaseES](https://github.com/jepusto/SingleCaseES) at
   `inst/shiny-examples/SCD-effect-sizes/`
2. Applies minimal compatibility patches for the WebAssembly runtime
   (e.g., removing `stopApp()` and stubbing `rclipboard`)
3. Runs `shinylive::export()` to produce a fully static site in `docs/`

`docs/` is served by GitHub Pages. A scheduled GitHub Action rebuilds the site
weekly so that updates to the upstream repository propagate automatically.

## Local development

Requires R ≥ 4.3 and the `shinylive` R package.

```bash
Rscript build.R
Rscript -e "httpuv::runStaticServer('docs', port = 8000)"
# then open http://localhost:8000
```

## Deployment

Deployment is handled by `.github/workflows/deploy.yml`. Triggers:

- weekly on schedule (Monday 04:00 UTC)
- manually via the Actions tab
- automatically when `build.R` changes

## Credits

All statistical methodology and the underlying app are by James E. Pustejovsky,
Man Chen, Paulina Grekov, and Daniel M. Swan.
See the [upstream repository](https://github.com/jepusto/SingleCaseES) for
citation details.
