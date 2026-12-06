# Roger

Push-to-talk dictation for macOS. Overview, layout and usage: [README.md](README.md).

## Build and test

```bash
swift build
swift test
./scripts/bundle.sh                # builds and installs ~/Applications/Roger.app
./scripts/reset-permissions.sh     # only after an ad-hoc signed bundle, see below
```

`bundle.sh` signs with a Developer ID certificate if one is in the keychain, otherwise ad hoc (it prints `[signiert: -]`). An ad-hoc signature changes with every build: macOS keeps showing the old microphone and accessibility grants, but they no longer apply, and the app starts and does nothing.

After a change that needs a manual check in the app, the agent runs `bundle.sh` and, for an ad-hoc build, `reset-permissions.sh` itself (it quits a running Roger). The user then only opens `~/Applications/Roger.app` and grants both permissions again. With a Developer ID signature, skip the reset; the grants stay valid.

To test a language model download, offer a language that is not loaded yet (models cannot be uninstalled):

```bash
defaults write com.mbr.roger com.mbr.roger.languages -array de_DE en_US fr_FR
defaults delete com.mbr.roger com.mbr.roger.languages   # back to the built-in list
```

## Workflow

Changes are planned with OpenSpec (`openspec/`, skills in `.claude/skills/`). The skills need the CLI: `npm i -g @fission-ai/openspec@2.3.0`. Before `propose`, if on `main`, create the branch `<feature|fix|infra>/<issue>-<slug>` from an up-to-date `main`; all artifacts and code of the change live on it. Flow: propose, review the artifacts, `openspec validate --strict`, apply, archive. Archiving is the last commit inside the pull request, not a step after the merge. Project rules for the artifacts are in `openspec/config.yaml`.

## Conventions

- Commits: subject line only, English, lowercase, imperative (`add …`, `make …`).
- Issues: English. Pull requests: German.
- Design decisions: ADRs in `docs/adr/`. Code does not reference them.
