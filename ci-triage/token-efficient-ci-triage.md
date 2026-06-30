# Token-Efficient DevSecOps: Log & PR Run Triage

> Referencia-playbook ahhoz, hogyan elemezz logokat és GitHub PR/CI futásokat
> LLM-mel **anélkül**, hogy elégetnéd a tokent. Vezérelv végig: a modell az
> utolsó lépcső, nem az első.

---

## Alapelv: a token ítéletre kell, nem keresésre

A drága (token-igényes) réteget csak akkor hívd, ha **ítéletet** kérsz a
modelltől. A **keresés** determinisztikus eszközök dolga (`rg`, `jq`, scannerek,
template miner). Ha nyers logot vagy teljes diffet tolsz be, pazarolsz — és a zaj
el is homályosítja a tényleges jelet.

Mentális modell:

```
determinisztikus szűrés  →  szűk, gyanús halmaz  →  LLM (csak ítélet)
        (olcsó)                                          (drága)
```

Általános karok minden token-tudatos pipeline-ban:

- **Strukturált input** (JSON log, mezőkre szűrés) > szabad szöveg.
- **Csak a flagged rész + minimális context** menjen be, sose a teljes window.
- **Prompt caching** a stabil részekre (system prompt, repo-kontextus) —
  ismétlődő hívásnál ez a legnagyobb megtakarítás.
- **Tiered modell**: olcsó/kis modell triage-re, drága csak a tényleg
  kétértelmű esetekre (pl. Haiku → Opus eszkaláció).

---

## 1. Log condensing — kész külső eszközök

Nem kell saját tömörítőt írni. Három réteg, más-más célra:

### Template mining (megbízható alap)
- **Drain3** — online log template miner, fixed-depth parse fa. A változó
  részeket (`IP`, user, számok) `<*>` placeholderre cseréli → millió sorból
  pár száz template. De facto standard, Python package, állapot perzisztálható
  (inkrementális tanulás session-ök között). Pontosabb, ha előbb leszeded a
  strukturált részeket (timestamp, hostname, severity).

### LLM-context-specifikus tömörítő (a tipikus use case)
- **logpare** (npm) — szemantikus log-tömörítés kifejezetten LLM context
  window-hoz, ~60–90% token-csökkentés (Drain alapon). CLI-ből pipe-olható:
  `cat /var/log/syslog | logpare`. Kimenet: top-template-ek frekvenciával +
  ritka események külön kiemelve — pont a hasznos jel anomáliadetektálásnál.

### Task-aware reduction (kutatási frontvonal)
- **LogSieve** és hasonlók — a Drain/Spell strukturálisan absztrahál, de
  *agnosztikus* a sorok szemantikai relevanciájára. A task-aware megközelítés
  CI-log redukcióra megy: csak a feladat szempontjából releváns sorok maradnak.
  Közelebb áll a CI-pipeline / scanner-output sűrítéshez.

**Praktikus felállás:** Drain3 vagy logpare a determinisztikus elő-szűrésre,
és csak a kiemelt template-ek + rare events mennek a modellbe. logpare =
gyorsabb belépő (kész CLI); Drain3 = jobb, ha állapotot perzisztálnál vagy
Loki/ClickHouse pipeline-ba kötnéd.

---

## 2. GitHub PR / CI futás elemzése — a költség-létra

A futások elemzésénél is van olcsóság-létra; a legtöbb esetben meg sem kell
nézni a nyers logot. Mindig a legolcsóbb réteggel kezdj, és csak akkor
eszkalálj, ha az nem konkluzív.

| Réteg | Forrás | Költség | Mit ad |
|-------|--------|---------|--------|
| 0 | `gh pr checks <PR>` | ~ingyen | PR-szintű státusz (kell-e mélyebbre menni) |
| 1 | annotations (Checks API) | apró, strukturált | tömör failure/warning üzenetek path:line-nal |
| 2 | `gh run view <id> --log-failed` | közepes | csak a bukott stepek logja |
| 3 | `gh run view <id> --log \| grep` | drága | teljes log szűrt szelete (fallback) |

### Kulcs-parancsok

```bash
# 0. PR -> run-ok összekötése
gh pr checks <PR>

# 1. annotations: PR head SHA -> check-runs -> csak a failure-ök
SHA=$(gh pr view <PR> --json headRefOid -q .headRefOid)
gh api "repos/OWNER/REPO/commits/$SHA/check-runs" \
  --jq '.check_runs[] | select(.conclusion=="failure") | {id,name}'
gh api "repos/OWNER/REPO/check-runs/<CHECK_RUN_ID>/annotations" \
  --jq '.[] | select(.annotation_level=="failure")'

# 2. csak a bukott step logja
gh run view <RUN_ID> --log-failed

# 3. fallback: teljes log + grep (csak ha kell)
gh run view <RUN_ID> --log | grep -iE 'error|fail|panic|fatal'

# több PR / flaky-detektálás: futások listája idősorosan
gh api "repos/OWNER/REPO/actions/runs?head_sha=$SHA" --paginate \
  --jq '.workflow_runs[] | select(.conclusion=="failure") | .id'
```

### Élő követés (watch)

A natív eszköz a `gh run watch`. A token-helyes minta: a watch az
**emberé/terminálé**, ne a modellé — sok kimenetet ont. Tiszta kompozíció:

```bash
gh run watch <run_id> --exit-status && echo ok || ./pr-ci-triage.sh <PR>
```

`--exit-status` blokkol, amíg kész nincs, és nem-nulla exittel tér vissza
bukáskor → a triage (és a modell) **csak a bukás után** indul. A watch maga
ingyen a token szempontjából, mert nem kerül context-be.

### ⚠️ Buktatók

- **`--log-failed` néha csendben üres** (cli/cli #10551). A fallback (3. réteg)
  ezért **nem opcionális** — a triage ne jelentsen „nincs hiba"-t, amikor csak
  a log API hibázott.
- Org/enterprise ruleset workflow-k nem mutatnak workflow-nevet (GitHub API
  limit) — PR-hez tartozó futásokat `gh pr checks`-szel nézz.

---

## 3. Referencia-script: `pr-ci-triage.sh`

Read-only (soha nem rerun/cancel/delete). Egy PR-számból indul, végigmegy a
háromrétegű létrán, minden réteget token-cappel.

### Flagek

```
./pr-ci-triage.sh <PR_NUMBER> [--repo OWNER/REPO]
                              [--watch]             blokkol, amíg a futások végeznek
                              [--max-log-lines N]   (default 200)
                              [--layer 1|2|3|all]   (default all)
```

### Token-tudatos viselkedés

- Layer 1 az alapértelmezett első pass: failure/warning annotations,
  üzenet 300 karakterre vágva → tipikusan pár sor.
- Layer 2 csak `--log-failed`, `tail -n MAX_LOG_LINES` cappel.
- Layer 3 csak akkor lép be, ha a `--log-failed` üres → grep-elt szelet,
  nem nyers dump.
- **`--watch` mód:** a watch progress a **stderr**-re megy (kimarad a
  context-be töltött stdout-ból). Ha minden zöld → `exit 0` **üres stdout-tal**,
  nulla token a modellnek. Triage csak bukásra fut.

---

## 4. Claude Code integráció

Sima bash, a Bash tool-on át hívható.

### Engedélyezés (`.claude/settings.json`)

```json
{ "permissions": { "allow": ["Bash(./pr-ci-triage.sh:*)", "Bash(gh:*)"] } }
```

A `gh`-t is, mert a script belül azt hívja.

### Hogyan tudjon róla az agent

- **SKILL.md / CLAUDE.md sor:** „PR CI elemzéshez használd a
  `./pr-ci-triage.sh <PR> --layer 1`-et, ne nyers `gh run view --log`-ot."
  Ez a script mint **context-védő korlát** — megakadályozza, hogy az agent
  reflexből a teljes logot húzza be.
- **Eszkalációs logika:** `--layer 1` → ha nem konkluzív, `--layer 2`.
- Üres kimenet `--watch`-csal = zöld CI, modell-hívás nélkül jelenthető.

### ⚠️ watch + timeout

A Bash tool-nak van parancs-timeout-ja. A `gh run watch` percekig blokkolhat →
az agent azt hiheti, elakadt. Két opció:
1. A blokkoló watch-ot **terminálban** futtasd, az agent csak a kész állapotot
   triage-elje (`--watch` nélkül). Tisztább munkamegosztás.
2. Ha mégis agent watch-ol: állíts explicit, hosszú timeout-ot a Bash-hívásra.

---

## 5. Lessons (→ `tasks/lessons.md`)

- A token **ítéletre** kell, nem keresésre. Determinisztikus szűrés (rg/jq/
  scanner/template miner) elöl, LLM a legszűkebb szeleten.
- A költség-létra fix: **annotations → failed-step log → full-log grep**.
  Mindig a legolcsóbb réteggel kezdj, csak bukásra/nem-konkluzív esetre eszkalálj.
- `gh run view --log-failed` megbízhatatlan (üres kimenet, #10551) → a fallback
  kötelező; ne tévessz „nincs hiba"-ra log-API hibánál.
- `gh run watch` progress **stderr-en** marad. Ha `2>&1`-gyel összevezeted a
  streameket egy skill-lépésben, visszahozod a zajt a context-be — elveszik a
  megtakarítás.
- watch-ot **ne agentből** futtass timeout-cap nélkül.
- Prompt caching a stabil system prompt / repo-kontextus részekre =
  legnagyobb megtakarítás ismétlődő hívásnál.
