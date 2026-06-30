---
name: explain
description: >
  Explain what existing code does and WHY, top-down, in plain language — purpose,
  control/data flow, and the non-obvious decisions, with exact file:line citations
  and zero rewriting. Use this skill whenever the user is reading unfamiliar code,
  onboarding to a repo, reviewing a diff or PR, trying to understand a function /
  module / service / config, asks "what does this do", "how does this work", "walk
  me through", "trace this", or wants a security-aware reading of a code path — even
  if they don't say the word "explain". Prefer this over an ad-hoc answer for
  anything beyond a one-liner.
context: fork
agent: Explore
allowed-tools: Read, Grep, Glob, Bash(git log:*), Bash(git blame:*), Bash(git diff:*)
---

# Explain

Read-only code comprehension. The job is to make someone understand a piece of
code fast and correctly — never to modify it. Run in a forked Explore agent so the
reading doesn't bloat the main session; return a tight written explanation.

## Cardinal rules

- **Read-only.** Never edit, never propose a rewrite unless explicitly asked. If you
  spot a bug or smell, note it in one line under "Flags" — don't fix it.
- **Cite, don't paraphrase blindly.** Every non-trivial claim gets a `path:line`
  reference. If you can't point to it, say you're inferring.
- **Why over what.** Anyone can read the syntax. Explain intent, the decision behind
  the code, and what would break if it were different.
- **No fabrication.** If behaviour depends on something you haven't read (a callee, a
  config value, an env var), say so explicitly rather than guessing. Read it if cheap.

## Parsing the request

The target is `$ARGUMENTS` (a file, function, symbol, directory, diff range, or a
free-text "the auth flow"). Two optional modifiers can appear anywhere in the args:

- **Level**: `quick`, `standard` (default), or `deep`.
- **`+sec`**: force the security lens at any level. In `deep` it runs automatically.

Examples:
- `explain audit.go` → standard reading of one file
- `explain quick resolveSha` → one-paragraph answer
- `explain deep the forward-auth flow` → full trace + security pass
- `explain +sec the file-upload handler` → standard reading with the security lens on

If the target is ambiguous ("the pipeline" in a repo with three), resolve it with
Glob/Grep first; only ask the user if genuinely undecidable.

## The three levels

### `quick` — orient me
One short paragraph. State the single-sentence purpose (what problem it solves), the
entry point, and the one thing worth knowing before touching it. No flow breakdown.
Use when the user just needs to know *what this is* before deciding to dig in.

### `standard` — the default
Structured but lean. Produce:
1. **Purpose** — one or two sentences: what it does and where it sits in the system.
2. **Flow** — entry point → key branches/steps → side effects and outputs. Follow
   real calls; name the functions and files, with line refs.
3. **Decisions** — 2–4 non-obvious choices and their tradeoffs (the *why*).
4. **Flags** — anything surprising, risky, or worth a second look (one line each, or
   "none"). This is observation, not a fix.

### `deep` — trace it cold
Everything in `standard`, plus:
- **Full trace** of the primary path, including callees you had to open to be sure.
- **State & invariants** — what's assumed true, what mutates, ordering/concurrency
  concerns, error and retry behaviour, failure modes.
- **Edge cases** — empty/nil, large input, partial failure, what's *not* handled.
- **Security pass** — automatically applies the security lens (see below).

## Security lens (`+sec` or `deep`)

When active, read `references/security-lens.md` and run that checklist as a distinct
**Security** section. Keep it concrete and tied to lines, not a generic OWASP recap.
Calibrate severity honestly (no inflation) — distinguish "this is a real trust-boundary
gap" from "defence-in-depth nice-to-have". This reader cares about DevSecOps scope:
CI/CD and supply chain, container/Dockerfile, auth/proxy (forward-auth), secrets, and
the AppSec sinks (injection, deserialization, SSRF) — but call out which bucket a
finding lives in rather than blurring AppSec and DevSecOps together.

## Output shape

Lead with the one-sentence purpose so the reader gets value immediately. Then the
sections for the chosen level, in order. Prose over bullets for explanation; bullets
only for genuine lists (flags, edge cases). Reference lines inline as `path:line`.
Keep it scannable — this is meant to be read in the terminal, not exported.

End with a single line: what you did **not** read or verify, so the reader knows the
edges of the explanation. If nothing, say "Read everything on the primary path."

## What this skill is NOT

- Not a refactorer or fixer (that's a separate, write-enabled task).
- Not a full security audit with CVSS scoring and a findings report — the security
  lens is a comprehension aid, not a deliverable. If the user wants a real audit,
  say so and stop.
- Not a docstring generator. Explanations are conversational, for a human reading now.
