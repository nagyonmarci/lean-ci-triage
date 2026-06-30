# Security lens

A comprehension-time checklist for reading code through a security eye. This is **not**
a formal audit — it surfaces concerns inline while explaining. Tie every observation to
a `path:line` and to a bucket (AppSec vs DevSecOps vs config), and rate it honestly:

- **real** — exploitable or a genuine trust-boundary gap on a reachable path
- **hardening** — defence-in-depth, good practice, not currently exploitable
- **note** — context worth knowing, no action implied

Don't inflate. A missing header on an internal-only service is `note`, not `real`.

## Trust boundaries first

Before anything else, identify where untrusted input enters the code being explained:
HTTP request bodies/params/headers, file uploads, message-queue payloads, webhook
bodies, CLI args, env vars from an untrusted source, deserialized data, LLM output fed
back into control flow. Everything below matters most *at and after* these boundaries.

## AppSec sinks (the "what" of injection)

- **Injection** — does untrusted data reach a SQL/NoSQL query, shell command, template,
  `eval`, path, regex, or LDAP filter without parameterization/escaping? Name the sink.
- **Deserialization / parsing** — untrusted data into `pickle`, `yaml.load`, Java
  deserialization, XML (XXE), or schema-less JSON used for control decisions.
- **SSRF** — does the code fetch a URL/host derived from input? Any allowlist?
- **Path traversal** — user-controlled segments joined into filesystem or storage keys.
- **AuthZ** — is there an authorization check on this path, or only authentication?
  Look for missing object-level checks (can user A act on user B's resource?).
- **Secrets in code** — hardcoded tokens/keys, secrets logged, secrets in error
  messages or in client-visible responses.
- **Output handling** — reflected/stored data rendered without encoding (XSS);
  sensitive data in logs at info level.

## DevSecOps / supply chain (this reader's home turf)

- **CI/CD** — for workflow files: are third-party actions pinned to a full commit SHA
  (not a tag/branch)? Are `permissions:` scoped down? Any `pull_request_target` with
  checkout of untrusted code? Secrets exposed to forks? Script injection via
  `${{ github.event.* }}` in `run:` blocks?
- **Dependencies** — unpinned or floating versions, install-from-curl-pipe-sh, postinstall
  scripts, lockfile absent. Is provenance/signature verified?
- **Containers** — Dockerfile running as root, `latest` base image, secrets in build
  args/layers, `ADD` of remote URLs, missing `USER`, broad `COPY . .` pulling secrets.
- **IaC / config** — overly broad IAM, public buckets, `0.0.0.0/0` ingress, disabled TLS
  verification, debug mode in prod paths.

## Auth & proxy patterns (matches this stack: Traefik / Authentik / forward-auth)

- Is this endpoint behind forward-auth, or does it assume an upstream already
  authenticated it? If the latter — can it be reached directly, bypassing the proxy?
- Trust of proxy-set headers (`X-Forwarded-*`, `X-Authentik-*`, remote-user headers):
  are they validated, or trusted blindly from any caller?
- Session/token handling: expiry, audience/issuer checks, replay, scope.

## Error & failure behaviour

- Does failing open vs failing closed matter here? An auth check that throws and gets
  swallowed may grant access.
- Do retries/backoff amplify load or replay side effects?
- Are errors leaking stack traces, queries, or internal hostnames to the caller?

## How to report it

Fold findings into the **Security** section of the explanation, ordered real → hardening
→ note. One or two sentences each, with the line and the bucket. Example tone:

> `audit.go:142` (DevSecOps, real) — the resolved action SHA isn't compared against the
> pinned value before use, so a moved tag would execute different code than intended.

If the path is clean, say so plainly — "No trust-boundary issues on this path; inputs
are parameterized and the endpoint sits behind forward-auth." Don't manufacture findings.
