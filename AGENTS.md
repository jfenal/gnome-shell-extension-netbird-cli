# AGENTS.md

GNOME Shell extension (GJS, ES modules) that drives the `netbird` CLI.
See README.md for features and the full list of `make` targets.

## Build and check

```sh
make test     # unit tests (gjs), no GNOME session needed
make lint     # ESLint; installs eslint with npm on first run
make shexli   # extensions.gnome.org static analysis (pip install shexli)
make dist     # dist/*.zip (gnome-extensions pack)
make rpm      # dist/*.rpm (noarch + src); runs the tests in %check
make smoke    # headless nested shell with a mock CLI; fails on JS errors
```

Run `make test` and `make lint` before committing. `pre-commit install`
runs `make shexli` on every commit touching packaged files.

## Gotchas

- New runtime directory: add it to `--extra-source` in the Makefile `dist`
  target, to `cp -pr` in the spec `%install`, and to the shexli hook's
  `files:` in `.pre-commit-config.yaml`.
- New test file: add it to both the Makefile `test` target and the spec
  `%check`.
- Wayland cannot reload the extension in place: use `make nested` or log
  out and back in.

## Release

1. Bump `Version:` in `gnome-shell-extension-netbird-cli.spec` and
   `version-name` in `metadata.json`; add a `%changelog` entry.
2. Add a matching `## [X.Y.Z] - YYYY-MM-DD` entry to `CHANGELOG.md` (Keep a
   Changelog format) with the same notes, plus a compare link at the bottom.
3. Commit as `build: X.Y.Z`.
4. Push `main`, then an annotated tag: `git tag -a vX.Y.Z -m "vX.Y.Z — summary"`.

COPR builds every push to `main` (see `.copr/Makefile`).
