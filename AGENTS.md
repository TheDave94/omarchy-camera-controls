# AGENTS.md

Standing instructions for any agent working in this repository (Claude Code, T3 Code, freebuff, Hermes).

## Startup

- On start, read the newest `.claude/handoffs/HANDOFF-*.md` if present (replaces `h7-handoff-inject` in harnesses without `SessionStart` hooks).
- Tag every factual claim `MEASURED`, `RELAYED`, or `UNMEASURED`.
- Never commit secrets or tokens; run `bin/verify.sh` before staging.

## Freebuff

- Freebuff is human-started interactive only (Freebuff Terms): never drive or wrap freebuff from scripts, tmux, or proxies.
- Use `bin/gitflow.sh` and `bin/sign.sh` from a feature-branch worktree or task clone; never run `bin/gitflow.sh pr ... --go` without an already-signed head.
- Freebuff has no `PreToolUse` or `Stop` hook layer: rely on git pre-commit hooks (`pre-commit install`) and `bin/verify.sh` before committing.

## Verification and land path

1. Work on a feature branch, never on the default branch.
2. Run `bin/verify.sh` and fix any findings.
3. Write evidence to untracked `COMMIT_MSG.txt`, sign with `bin/sign.sh --go`, then open/land via `bin/gitflow.sh`.
