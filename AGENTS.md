# Roger

Push-to-talk dictation for macOS. Overview, layout and usage: [README.md](README.md).

## Build and test

```bash
swift build
swift test
./scripts/bundle.sh                # builds and installs ~/Applications/Roger.app
./scripts/reset-permissions.sh     # required after every bundle, see below
```

The bundle is signed ad hoc, so its hash changes with every build. macOS keeps showing the old microphone and accessibility grants, but they no longer apply: the app starts and does nothing. After each `bundle.sh`, run `reset-permissions.sh` and grant both permissions again.

## Workflow

Changes are planned with OpenSpec (`openspec/`, skills in `.claude/skills/`): propose, review the artifacts, `openspec validate --strict`, apply, archive after merge. Project rules for the artifacts are in `openspec/config.yaml`.

## Conventions

- Commits: subject line only, English, lowercase, imperative (`add …`, `make …`).
- Issues: English. Pull requests: German.
