# lean-ci-triage

Two Claude Code skills and a language best-practices reference, focused on
keeping token usage surgical: the model sees the narrowest useful slice, not raw logs.

---

## Skills

### `ci-triage/` — Token-efficient GitHub PR / CI failure triage

Triage a failing PR with minimum token spend by walking a cost ladder — stop at the
first layer that explains the failure.

| Layer | Source | Cost | What you get |
|-------|--------|------|--------------|
| 0 | `gh pr checks` | ~free | PR-level status |
| 1 | Annotations (Checks API) | tiny, structured | failure messages with `path:line` |
| 2 | `--log-failed` | medium | only the failed steps' logs |
| 3 | full-log grep | expensive | filtered slice when Layer 2 is empty (gh bug [#10551](https://github.com/cli/cli/issues/10551)) |

**Requirements:** `gh` (authenticated) + `jq`

**Quick start:**

```bash
chmod +x ci-triage/pr-ci-triage.sh
./ci-triage/pr-ci-triage.sh 42
```

**Flags:**

```
./ci-triage/pr-ci-triage.sh <PR> [--repo OWNER/REPO]
                                  [--watch]              block until runs finish
                                  [--layer 1|2|3|all]    default: all
                                  [--max-log-lines N]    default: 200
```

`--watch` blocks until all in-flight runs finish; if everything passes the script exits 0
with no output — the model sees nothing and costs nothing.

**Claude Code integration** — add to `.claude/settings.json`:

```json
{ "permissions": { "allow": ["Bash(./ci-triage/pr-ci-triage.sh:*)", "Bash(gh:*)"] } }
```

Tell the agent via `CLAUDE.md`: *"For PR CI triage use `./ci-triage/pr-ci-triage.sh <PR>
--layer 1`, never raw `gh run view --log`."*

**Files:**
- [`ci-triage/pr-ci-triage.sh`](ci-triage/pr-ci-triage.sh) — the triage script
- [`ci-triage/token-efficient-ci-triage.md`](ci-triage/token-efficient-ci-triage.md) — full playbook
- [`ci-triage/lessons.md`](ci-triage/lessons.md) — named failure modes (FM-1..4) + triage-specific lessons (TL-1..6)

---

### `explain/` — Security-aware code explanation skill

A Claude Code skill that explains what code does and *why* — top-down, with exact
`file:line` citations, no rewriting. Three levels of depth; security lens optional or automatic.

**Levels:**
- `quick` — one paragraph, purpose + entry point
- `standard` *(default)* — purpose, flow, key decisions, flags
- `deep` — full trace, invariants, edge cases, automatic security pass

**`+sec` flag** — activate the security lens at any level:

```
/explain +sec the file-upload handler
/explain deep the forward-auth flow
/explain quick resolveSha
```

**Install:** copy the `explain/` directory into your Claude skills folder:

```bash
cp -r explain/ ~/.claude/skills/explain/
```

Then verify with `/skills` in Claude Code.

**Files:**
- [`explain/SKILL.md`](explain/SKILL.md) — skill definition
- [`explain/security-lens.md`](explain/security-lens.md) — security checklist reference (AppSec + DevSecOps + forward-auth)

---

## `languages/` — Language best practices (submodule)

[`languages/claude-code-best-practices`](languages/claude-code-best-practices) is a
submodule pointing to
[MuhammadUsmanGM/claude-code-best-practices](https://github.com/MuhammadUsmanGM/claude-code-best-practices):
CLAUDE.md starter templates for Go, Python, Next.js, React, plus guides on hooks,
multi-agent patterns, security practices, and more.

```bash
# After cloning this repo:
git submodule update --init
```

---

## See also

- [travisvn/awesome-claude-skills](https://github.com/travisvn/awesome-claude-skills) — curated skill list
- [alirezarezvani/claude-skills](https://github.com/alirezarezvani/claude-skills) — large community collection
