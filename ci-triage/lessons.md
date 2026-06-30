# lessons.md

> Két réteg. **1. rész** — általános, nevesített failure mode-ok (FM-1..4),
> review session-start-kor, MINDEN projekt-specifikus lesson elé. **2. rész** —
> témaspecifikus lessons (jelenleg: token-tudatos CI/log triage). A kettő
> összekapcsolódik: a 2. rész verifikációs leckéi az FM-3 konkrét instanciái.

---

# 1. rész — Named Failure Modes (általános)

> Seed entries, nem konkrét korrekcióból származnak. A négy nevesített failure mode
> Karpathy LLM-coding megfigyeléseiből (community + megerősítetlen 10-szabályos leak).
> Cél: az ágens ismerje fel, mikor *kompoundál* hibát ahelyett, hogy javítaná.

## FM-1: Kitchen Sink (overcomplication)
- **Pattern:** Bloated absztrakció, 1000 sor ott, ahol 100 elég. Nem kért feature,
  konfigurálhatóság, "flexibilitás", error handling lehetetlen esetekre.
- **Rule:** Minimum kód, ami megoldja a *konkrét* problémát. Semmi spekulatív.
  Single-use kódhoz nincs absztrakció.
- **Detect:** Ha a diff több réteget/osztályt vezet be, mint amennyit a kérés indokol,
  vagy ha 200 sor lehetne 50 → állj meg, írd újra mielőtt felmutatod.
- **Self-check:** "Egy senior engineer túlbonyolítottnak mondaná?"

## FM-2: Wrong Abstraction (premature/rossz absztrakció)
- **Pattern:** Egyszer használt logikára épített általános absztrakció, vagy rossz
  tengely mentén kiemelt közös rész, ami később mindenhol szivárog.
- **Rule:** Ne absztrahálj előre nem kért jövőbeli igényre. Duplikáció jobb, mint
  rossz absztrakció — előbb háromszor lásd a mintát, csak utána emeld ki.
- **Detect:** Ha az absztrakció bevezetésekor azonnal kivételt/flaget kell tenni bele
  egy hívóhely kedvéért → rossz a tengely, vissza inline-ra.

## FM-3: Optimistic Path ("feels fixed", happy-path feltételezés)
- **Pattern:** Az ágens késznek/javítottnak nyilvánít valamit *érzésre*, a happy path
  alapján, valódi verifikáció nélkül. Csak triviális dolgot tesztel.
- **Rule:** Bug-fixnél előbb reprodukáló teszt, aztán javítás, aztán a teszt zöld =
  javított. Nem amikor "úgy érzi". Azt teszteld, ami a *user előtt* robban, nem az
  apróságot. Ha valamit sehogy sem tudsz tesztelni → az kód-tervezési hiba, nem ok a
  kihagyásra.
- **Detect:** "Done" jelölés futtatott teszt / log / demonstrált korrektség nélkül →
  tiltott. Prove it works, vagy nincs kész.

## FM-4: Runaway Refactor (drive-by változtatás)
- **Pattern:** Nem kért "javítás" szomszédos kódon, formázás, kommentek átírása,
  refaktor olyanon, ami nem törött. Nem értett kód törlése side effectként.
- **Rule:** Surgical changes — csak azt érintsd, ami a kéréshez közvetlenül
  visszavezethető. Match existing style. Pre-existing dead code-ot jelezz, NE törölj.
  Csak a saját változtatásod által árvává tett import/var/függvény takarítható.
- **Detect:** Ha egy megváltozott sor nem vezethető vissza a user kéréséhez → ki belőle.

### Megjegyzés a 10-szabályos "leak"-ről
A FM-1..4 nevek a megerősítetlen 10-szabályos fájlból származnak (Karpathy nem
erősítette meg). A fenti *leírások* a dokumentált community-megfigyeléseken alapulnak,
nem a leak szó szerinti szövegén — azt szándékosan nem másoltam be, amíg a provenance
ismeretlen.

---

# 2. rész — Token-tudatos CI / log triage (témaspecifikus)

> Vezérelv: a token **ítéletre** kell, nem keresésre. Determinisztikus szűrés
> (rg/jq/scanner/template miner) elöl, az LLM a legszűkebb szeleten. A modell az
> utolsó lépcső, nem az első.

## TL-1: Költség-létra, mindig a legolcsóbb réteggel kezdj
- **Rule:** A sorrend fix: **annotations → failed-step log → full-log grep**.
  Csak nem-konkluzív / bukásos esetre eszkalálj a következő, drágább rétegre.
- **Detect:** Ha nyers `gh run view --log`-ot vagy teljes diffet töltesz be
  előbb, mint az annotations-t → rossz sorrend, állj vissza a 0/1. rétegre.

## TL-2: `--log-failed` üres-eset = NEM "nincs hiba"  ← FM-3 instancia
- **Pattern:** `gh run view --log-failed` néha csendben üres kimenetet ad
  (cli/cli #10551). Ha erre „nincs hiba"-t jelentesz, az happy-path feltételezés.
- **Rule:** A full-log grep fallback **nem opcionális**. Üres `--log-failed`
  esetén kötelező a 3. rétegre esni, mielőtt bármilyen „zöld/kész" állítást teszel.
- **Kapcsolat:** Ez az **FM-3 (Optimistic Path)** konkrét megjelenése —
  „a tool nem köpött hibát" ≠ „nincs hiba". Verifikálj, ne feltételezz.

## TL-3: A watch zaja maradjon stderr-en
- **Rule:** `gh run watch` progress-e a **stderr**-re megy, nem a context-be
  töltött stdout-ba. A triage-payload (a modellnek szánt szűk rész) a stdout.
- **Detect:** Ha `2>&1`-gyel összevezeted a streameket egy skill-lépésben,
  visszahozod a watch-zajt a context-be → elveszik a megtakarítás.

## TL-4: Blokkoló watch-ot ne agentből, timeout-cap nélkül
- **Pattern:** A Bash tool parancs-timeout-ja eltörik a percekig blokkoló
  `gh run watch`-on → az agent „elakadt"-nak hiszi.
- **Rule:** A blokkoló watch terminálban (emberként) fut, az agent csak a kész
  állapotot triage-eli; vagy ha mégis agent watch-ol, explicit hosszú timeout.

## TL-5: Strukturált input + cap, sose teljes window
- **Rule:** JSON log → mezőkre szűrés szabad szöveg helyett. Minden log-rétegen
  legyen `tail -n N` cap. Az LLM csak a flagged rész + minimális context-et lássa.

## TL-6: Prompt caching a stabil részekre
- **Rule:** Ismétlődő hívásnál a stabil system prompt / repo-kontextus cache-elve —
  ez a legnagyobb egyszeri megtakarítás token-tudatos pipeline-ban.

---

## Cross-ref: FM ↔ TL
- **TL-2 ⇒ FM-3.** A „log-API hibázott, nem a build" eset a happy-path
  feltételezés tipikus DevSecOps-megjelenése. Ha FM-3-at gyakorlod, TL-2 magától jön.
- **TL-1/TL-5 ⇒ FM-1.** A költség-létra és a cap a Kitchen Sink ellentéte:
  minimum input a konkrét ítélethez, semmi spekulatív context-behúzás.
