# GitHub settings

What this repository relies on in GitHub's settings, which no file here can set. Only the repository owner can change them.

## Rules for `main`

[Settings > Rules > Rulesets](https://github.com/itaihay/tamlil/rules), ruleset `main`:

- Changes arrive by pull request, merged by rebase, with every review thread resolved.
- Three checks have to pass: `Core (Mac)`, `Engine and app (simulator)` and `Set auto-merge`.

`Set auto-merge` is required so that a push can't merge before `auto-merge.yml` has looked at its files. Pull requests that touch `.github/`, `AGENTS.md`, `docs/agents/` or `scripts/` pass it too, and then wait for a manual merge.

## Actions

[Settings > Actions > General](https://github.com/itaihay/tamlil/settings/actions): "Require actions to be pinned to a full-length commit SHA" is on. Write each action as its SHA with the version in a comment, as in `tests.yml`.

## GitHub Apps

[Settings > GitHub Apps](https://github.com/itaihay/tamlil/settings/installations):

| App | Used for | Repositories |
|---|---|---|
| Claude | Agent work: branches, pull requests, issues and checks | Only the ones it works on |

An app that is no longer used is uninstalled. An app's permissions come as a set and can't be narrowed one by one, so limit its repositories instead.
