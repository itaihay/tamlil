## Where agent work happens

Do every piece of agent work in its own git worktree, on its own feature branch: never in the main checkout, and never on `main`. Agents run on this repo several at a time, and a worktree is what keeps one agent's edits, builds and branch clear of another's.

Name the branch for the work rather than for the worktree holding it, in lower-case words joined by hyphens, as in `copy-share-attribution`.

## Agent skills

### Issue tracker

Issues live in this repo's GitHub Issues (`itaihay/tamlil`), managed with the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

The five canonical triage roles, each label string equal to its name, and `internal-facing`, for issues and pull requests that nobody using the app would notice. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.
