# Nuanced: the twelve-season system

Design specification for the draping session, the season decision, the palettes and the makeup families.

| | |
|---|---|
| Status | **Provisional.** Every number comes from colour-analysis convention and colour reasoning. None has been checked against real faces. |
| Data | `docs/design/season-palettes.json`, built by `python3 docs/design/generate_season_palettes.py` (standard library only) |
| Checks | `python3 docs/design/validate_season_palettes.py` (86 checks, all passing; results in section 10) |
| Research | `docs/research/seasonal-analysis.md` |
| Colour space | CIELAB / LCh, D65, the same maths as `LabColor` in FaceScan. Colour difference is CIEDE2000 ("ΔE" below). |

If this document and the JSON ever disagree, the JSON is what the validator checked.

## 0. At a glance

1. **One of twelve, decided by her own eyes.** The session is a stack of drapes under her chin, flipped one by one. Her picks place her on three axes (warm or cool, lighter or deeper, soft or bright); the nearest season leads; a face-off between the two closest seasons settles it.
2. **Skin depth is not an input to the season.** Light or deep means which colours harmonise *relative to her*, and only her picks say so. The photo never reads light or deep, and neither skin depth nor contrast enters the decision.
3. **The photo is a weak prior.** It picks the opening clash, fills an axis she skipped at about a third of the weight, and breaks ties between seasons that are level. It never enters an axis she answered.
4. **Every comparison changes one thing** (hue, lightness or chroma), is built around her own depth, and stays clear of her skin colour.
5. **Depth changes the rung, never the season.** A season's palette is nudged a few L* toward her depth, and its makeup is generated per depth band so it shows on her skin. A Light Summer with very deep skin gets a berry rose lip, not a baby pink and not a Deep Winter wine.
6. **About 24 to 33 flips, roughly 2¼ to 3¼ minutes.**

## 1. How this design was chosen

Three designs were scored on three lenses, 1 to 10.

| Design | Fidelity to analysts and research | Fairness and resolution for deep and brown skin | Colour science, implementation, testability |
|---|---|---|---|
| Analyst-faithful | **9.** Runs the session as analysts describe it: grey cape, a red temperature test, a non-eliminating metals round, a best-of-three face-off, a reveal. Evidence gathers before anything is ruled out. | **8.** Personal mid, skin guard, no depth in the score. But gold is down-weighted on deep skin (depth touching a vote) and raw contrast gives a deep lean that deep skin can rarely trigger. | **7.** Clear pseudo-code, but palette bands, neutrals and skip colours are set season by season, and one reading per axis makes it fragile. |
| Deep-skin-first | **8.** Coarse-then-fine questions match how analysts narrow down; long, and its olive round and tie-break are sensible. | **9.** The strongest here: shows raw contrast repeats the old bias, keeps every drape clear of the skin, asks each axis twice in two hue families, checks makeup against the skin. Deep skin still gets an extra warm metal. | **7.** Sound formulas; season-specific axis weights work well. Ten or more rounds with many special weights; hand-set neutrals and accents. |
| Colour-science | **6.** Contradicts the research on the Autumns (it moves Warm Autumn off "soft"); the double-check and split logic is clever but unlike any described session. | **8.** No value prior at all, a strict "no depth argument" invariant, metals that never offer extra warm options by depth. | **9.** One generator for everything, drapes that carry their own votes, a data format and a list of invariants. |

**Base: analyst-faithful** (the session's shape, the opener, the best-of-three face-off, the reveal, the confidence wording, the makeup bands). Grafted in:

- From **deep-skin-first**: each axis asked twice, coarse then fine, in two hue families; season-specific axis weights; drapes kept clear of the skin and in hue families away from skin's own hue; the makeup visibility pass; turning warm lips and blush toward red on deeper skin; the absolute-threshold baseline as a test.
- From **colour-science**: the fully parametric generator and one data file; drapes carrying their votes; no value prior for anyone; the decision taking no depth argument as a tested invariant; the same metals for every depth; face-off pairs that are the same role in both seasons, pushed apart when too alike; the invariant list.

**Where research overruled a design**

| Design said | Research says | This spec |
|---|---|---|
| Colour-science: Warm and Deep Autumn sit mid-chroma, not soft. | Warm Autumn is Warm + Soft, "medium-low in chroma"; Deep Autumn "medium chroma" (ordinal, one main source). | Warm Autumn C −0.4, Deep Autumn C −0.1. Tunable. |
| Analyst-faithful: gold counts less on skin below L* 58. | The whole metals test is weak on deep skin, and gold preference is partly habit; no source singles out gold. Depth must not touch the decision. | One low weight for every metal at every depth. |
| Analyst-faithful: polished gold moves to "also works" for cool seasons on deeper skin. | "Never infer a metal from depth." | Removed. Her own pick is always shown as her pick. |
| Analyst-faithful, deep-skin-first: contrast gives a value lean. | Use contrast as a tie-break at most; on deep skin it comes from eye whites and teeth, which FaceScan does not measure. | Contrast is not an input to the season at all. |
| Existing code and one design: olive maps to warm (+0.5 or +0.1). | Olive has no agreed treatment; do not raise any season on olive alone. | Olive gives no temperature prior. An olive check shapes the palette only. |
| Deep-skin-first, colour-science: a near-skin "putty" or "ashen" clash when the photo is unsure. | Wording must be about the colour; nothing supports a near-skin colour as a clash. | Two loud extremes instead; she sees for herself which one fights. |
| Colour-science: metals in two rounds; others: a fourth warm metal for deep skin. | Metals are theatre plus one clue. | One round, three metals, the same for everyone. |

**Where research is only practitioner opinion, the design is tunable**: the season coordinates, the axis weights, the order of the rounds, the metals lists, the olive variant and every makeup number live in the JSON, not in code.

## 2. Principles

1. Her drape choices outrank the photo. The photo orders the opener and breaks ties.
2. Everything is computed in CIELAB / LCh. No ethnicity or demographic input or concept anywhere.
3. Depth never gates a season: all twelve are reachable from all ten depth levels (tested).
4. Wording is kind and plain. "Deep", never "dark", about a person. A clash is about the colour.
5. Every colour has a plain name and a hex. No brand names. No colour is taken from a published palette.
6. The app says what is unvalidated, and never quotes an accuracy figure.

## 3. The season model

Three axes, each −1 to +1:

- **T, temperature**: −1 cool (blue-based) to +1 warm (yellow-based).
- **V, value**: −1 lighter to +1 deeper. It means which colours harmonise with her, judged around her own depth. It never means how deep her skin is.
- **C, chroma**: −1 soft (greyed) to +1 bright (clear).

Each season is one point. Exactly one axis sits at ±1: its dominant trait. The four seasons at a temperature pole (Warm Spring, Warm Autumn, Cool Summer, Cool Winter) are fully warm or cool; the other eight lean. There is no neutral season, so "balanced" is a normal answer that lands on one of the eight.

| Season | Dominant | Secondary | T | V | C | Ring neighbours | Sister | Palette contrast | Elsewhere called |
|---|---|---|---|---|---|---|---|---|---|
| Light Spring | Light | Warm | +0.45 | -1.00 | +0.35 | Light Summer, Warm Spring | Light Summer | low | – |
| Warm Spring | Warm | Bright | +1.00 | -0.40 | +0.55 | Light Spring, Bright Spring | Warm Autumn | medium | True Spring |
| Bright Spring | Bright | Warm | +0.40 | -0.10 | +1.00 | Warm Spring, Bright Winter | Bright Winter | high | Clear Spring |
| Light Summer | Light | Cool | -0.45 | -1.00 | -0.30 | Cool Summer, Light Spring | Light Spring | low | – |
| Cool Summer | Cool | Soft | -1.00 | -0.40 | -0.40 | Soft Summer, Light Summer | Cool Winter | medium | True Summer |
| Soft Summer | Soft | Cool | -0.40 | -0.05 | -1.00 | Soft Autumn, Cool Summer | Soft Autumn | low | Muted Summer |
| Soft Autumn | Soft | Warm | +0.40 | +0.05 | -1.00 | Warm Autumn, Soft Summer | Soft Summer | low | Muted Autumn |
| Warm Autumn | Warm | Soft | +1.00 | +0.40 | -0.40 | Deep Autumn, Soft Autumn | Warm Spring | medium | True Autumn |
| Deep Autumn | Deep | Warm | +0.45 | +1.00 | -0.10 | Deep Winter, Warm Autumn | Deep Winter | high | – |
| Deep Winter | Deep | Cool | -0.45 | +1.00 | +0.35 | Cool Winter, Deep Autumn | Deep Autumn | high | – |
| Cool Winter | Cool | Bright | -1.00 | +0.40 | +0.55 | Bright Winter, Deep Winter | Cool Summer | high | True Winter |
| Bright Winter | Bright | Cool | -0.40 | +0.10 | +1.00 | Bright Spring, Cool Winter | Bright Spring | high | Clear Winter |

**Ring** (each season has two neighbours): Light Spring – Warm Spring – Bright Spring – Bright Winter – Cool Winter – Deep Winter – Deep Autumn – Warm Autumn – Soft Autumn – Soft Summer – Cool Summer – Light Summer – back to Light Spring.

**Sisters** share the dominant trait across the temperature line (Light Spring / Light Summer, Bright Spring / Bright Winter, Deep Autumn / Deep Winter, Soft Autumn / Soft Summer). The four pole seasons pair across the ring by temperature (Warm Spring / Warm Autumn, Cool Summer / Cool Winter), because tonal schools treat them as sisters and they turn up as runners-up in practice.

The coordinates follow the ordinal descriptions in the research (lightest, lowest chroma, leans warm). The numbers are this project's own; no source publishes any.

## 4. The decision procedure

### 4.1 Inputs

- `profile: PersonalColorProfile` (the photo's estimate).
- `confirmedDepth` (the depth step she confirmed). Used to build drapes and pick the makeup rung. **Not used by anything in this section.**
- `choices: [DrapeChoice]`, in order. A later choice for the same round replaces the earlier one, and rounds that were built on it are asked again.

### 4.2 The photo prior

```
prior(profile) -> (pT, pV, pC), each a number or none
  pV = none                                   always: the photo never reads light or deep
  if not profile.undertone.isStated: pT = pC = none
  else:
    pT = { cool −0.8, neutralCool −0.4, neutral 0, neutralWarm +0.4, warm +0.8, olive none }[undertone.family]
    if oliveLean == slight and pT != none: pT = pT × 0.5
    pC = clamp(0.8 × chroma.score, −0.8, +0.8)
```

`depth`, `contrast`, `redness`, `lips` and `skin` are not read here.

The prior may: choose the opener's clash; fill an axis she never answered, at weight 0.35; break a tie between seasons within 0.02 of each other; supply the "we guessed" line shown after she picks.

The prior may not: enter an axis she answered; add confidence; say anything about light or deep.

The prior is **retired** for the rest of the session when she picks the opener's clash as her favourite, or when her answers on both temperature and chroma (each with evidence of at least 1.5) sit 1.0 or more from the prior. A retired prior no longer fills or breaks ties.

### 4.3 Votes

Every option of every round carries its votes in the JSON (`drapes.rounds[].branches`). A vote is (axis, value, weight).

| Round | Pick | Vote |
|---|---|---|
| `opener` | a suit | none |
| `opener` | the clash | none; the prior is retired |
| `metals` | gold / silver | T +0.7 / −0.7, weight 0.5 |
| `metals` | rose gold, or "both look good" | T 0, weight 0.25 |
| `temp.poles` | warm / cool | T +0.7 / −0.7, weight 1.0 |
| `temp.poles` | can't tell | T 0, weight 0.5 |
| `temp.strength` after warm | cool-leaning / warm-leaning / fully warm green | T −0.4 / +0.4 / +1.0, weight 1.25 |
| `temp.strength` after cool | warm-leaning / cool-leaning / fully cool green | T +0.4 / −0.4 / −1.0, weight 1.25 |
| `temp.strength` after can't tell | cool / balanced / warm green | T −0.7 / 0 / +0.7, weight 1.25 |
| `temp.tiebreak` | orange / fuchsia | T +1 / −1, weight 1.0 |
| `value.triad` | lighter / middle / deeper | V −1 / 0 / +1, weight 1.0 (can't tell: V 0, weight 0.5) |
| `value.refine` after lighter | lighter / middle | V −1 / −0.2, weight 1.0 |
| `value.refine` after middle | a bit lighter / a bit deeper | V −0.6 / +0.6, weight 1.0 |
| `value.refine` after deeper | middle / deeper | V +0.2 / +1, weight 1.0 |
| `chroma.triad`, `chroma.refine` | soft / middle / bright | the same pattern on C |
| `olive` | clear / softened | none; sets the palette's olive variant |
| `faceoff.1` to `.3` | one of the two seasons | one pair to that season |

Can't tell in a refine round is the midpoint of its two options at weight 0.5. Can't tell elsewhere casts no vote unless the table says so. A skipped round (`<roundId>.skipped`) counts as answered, casts no vote and counts as a can't tell for confidence.

The pole picks vote ±0.7, not ±1: "on the warm side" is not yet "fully warm". The strength round is what reaches a pole. The olive check casts no vote because it changes two things at once (greener and softer), so it is not clean chroma evidence.

### 4.4 Estimate, distance, ranking

```
for each axis a:
  W[a] = sum of vote weights on a
  if W[a] > 0:  e[a] = sum(value × weight) / W[a];   k[a] = min(1, W[a] / 2.0)
  else if prior[a] exists and the prior is not retired:  e[a] = prior[a];  k[a] = 0.35
  else:  e[a] = 0;  k[a] = 0                 an axis nobody has spoken on favours no season

weight(s, a) = 1.4 if a is season s's dominant axis, 1.0 if its secondary axis, else 0.7
d(s)  = sum over a of weight(s, a) × k[a] × (e[a] − s[a])²
dp(s) = sum over axes with a prior of weight(s, a) × (prior[a] − s[a])²      (0 when the prior is retired)

rank: repeatedly take, from the seasons within 0.02 of the smallest remaining d,
      the one with the smallest dp, then the earliest in Season.allCases
```

The season-specific weights implement the convention that the dominant trait matters most: a Light season must match on value before anything else. With them every season leads for some pattern of answers (section 10).

The twelve do not cover every combination (deep + cool + soft, deep + warm + bright, light + cool + bright). The distance is the nearest-season rule for those: the nearest season is named, the unmatched trait is reported as a lean (4.8) and confidence is capped (4.7). The classic shortcuts (warm + deep means muted, cool + deep means bright) are not built in anywhere.

### 4.5 Which round comes next

```
nextRound(profile, choices):
  (the opener is shown first and decides nothing; see 5.3)
  1. metals            if unanswered
  2. temp.poles        if unanswered
  3. temp.strength     if unanswered     (branch by the temp.poles answer)
  4. temp.tiebreak     if unanswered and the second look is needed:
                         temp.poles was can't tell, or
                         temp.strength picked the side opposite temp.poles, or
                         gold or silver picked the side opposite temp.poles
  5. value.triad, 6. value.refine        (branch by the value.triad answer)
  7. chroma.triad, 8. chroma.refine      (branch by the chroma.triad answer)
  9. olive             if unanswered, the undertone is stated, oliveLean is slight or olive, and the prior is not retired
  10. face-off:  (A, B) = the first two seasons of rank(), computed from rounds 1-8 only and frozen
        a, b = pairs won by A, by B;  n = pairs answered
        stop when a == 2 or b == 2 or n == 3
        stop when n == 1 and a == 1 and margin × κ >= 0.5      (one confirming pair when A was clearly ahead)
        otherwise return faceoff.(n + 1)
  return nil
```

`margin = (d(B) − d(A)) / (d(B) + d(A))` (0 when both are 0) and `κ = mean of k over the three axes`, both taken when the face-off starts.

Which rounds run depends only on her choices and on whether the photo read olive. The photo's temperature and chroma never add or remove a voting round.

### 4.6 The verdict

```
verdict(profile, choices) -> SeasonVerdict
  season   = B if b > a, else A        a tie, including all can't tell, stays with A
  runnerUp = the other of A and B
  basis    = photoEstimate if no axis has a vote
             yourChoices   if all three axes have votes, or the face-off was won
             both          otherwise
```

The face-off wins over the three axes because it is the only like-for-like look at the two real palettes. It takes two pairs to overturn the leader, and doing so costs confidence.

With no choices at all this is the photo's estimate: value is unknown, so the estimate rests on temperature and chroma only, and is shown as traits ("the photo suggested cool-leaning, fairly clear colouring; it can't say lighter or deeper") unless both are present.

### 4.7 Confidence

A consistency index, not an accuracy estimate. Never shown as a percentage.

```
F = 0.30  A won 2-0, or A won the single confirming pair
    0.18  A won 2-1, or otherwise ahead
    0     level
    0.15  B won 2-0
    0.08  B won otherwise
confidence = 0.20 + 0.15 × κ
           + (season == A ? +0.25 : −0.10) × margin × κ
           + F
           − 0.05 × min(number of can't tell or skipped answers, 4)
           − 0.05 if the second look was needed
if d(season) > 0.60:  confidence = min(confidence, 0.60)      a poor fit: between seasons
clamp to 0.15 ... 0.90
if κ == 0:  confidence = 0.15                                 nothing is known
if no axis has a vote:  confidence = min(confidence, 0.35)    photo only
```

| Confidence | Say | Show |
|---|---|---|
| 0.75 and up | "a clear match" | the season; the runner-up as a neighbour to borrow from |
| 0.55 to 0.74 | "a strong lean" | the season with its close second |
| below 0.55 | "a close call" | the season, the runner-up's palette beside it, and an offer to drape again in daylight |

The cap stays at 0.90 until the method is validated.

### 4.8 What the verdict says

`SeasonVerdict.reasons`, most important first:

1. The face-off: "In the final face-off you chose Deep Winter over Deep Autumn."
2. Any axis where her answer sits 1.0 or more from the photo: "The photo suggested warm colouring; your eyes chose cool. Your eyes win."
3. Her three answers in her own words: "You chose cooler, deeper, clearer."
4. A lean, for any axis with full evidence where her answer sits 0.6 or more from the season: "You also leaned deeper than most Soft Summers: borrow the deepest colours from Deep Winter."
5. When confidence is below 0.55: "Soft Autumn is a close second."
6. With `basis == photoEstimate`: "This is the photo's estimate only; your own eyes decide."

### 4.9 Special cases

**Light or deep is judged relative to her.**
- Skin depth has no term in `prior`, `e`, `d`, `rank`, the round order or the confidence. The same choices give the same season at any depth.
- The photo's value prior is absent for everyone. Hair, eyes and contrast say nothing about value here: where nearly everyone has deep hair and eyes, they tell an analyst nothing, and the drapes decide.
- The lighter / middle / deeper drapes are built around her personal mid (5.2), so "lighter" on deep skin is a luminous colour, not a chalky tint, and "deeper" on light skin is not near-black.
- Light drapes carry the most contrast against deep skin (and deep drapes against light skin), so a "lighter" pick may partly be a "pop" pick. Three guards: the soft-or-bright rounds run at the lightness she just chose, so lighter + bright leads to a Bright season and lighter + middle to a Light one; the refine round asks again against the middle in another hue; the face-off compares the two real palettes. Whether these are enough needs real sessions (section 8).

**Neutral.** `neutral` maps to pT 0: no lean, the two-extremes opener, and the eight leaning seasons equally near until she answers. `neutralCool` and `neutralWarm` map to ∓0.4, where the eight leaning seasons sit.

**Olive.** Never a season and never "warm". An olive family gives no temperature prior; a slight olive lean halves it. Olive changes three things only: the opener's clash is tangerine; the olive check runs; her palette takes the olive variant if she chooses "softened" (6.4). No season's score moves on olive.

**Undertone not stated** (`undertone.isStated == false`). No prior on any axis. The two-extremes opener runs, no "we guessed" line is shown, nothing is filled or tie-broken by the photo, and the result rests on her choices alone. The reveal says so.

**Contrast absent, or present.** Contrast is not an input, so nothing changes. Raw `contrast.level` cannot read "high" on skin below about L* 48 with ToneProfile's thresholds, so using it would repeat the old bias on a new axis. If contrast is ever brought back it must be the depth-relative form, `ln(ratio) / ln((skin L* + 16) / 24)`, and only as a tie-break.

**Her choices contradict each other.**
- Metal against drapes, or poles against strength: the second look runs in a third hue pair. All the votes count; if she still splits, T lands near 0, which is a real answer, and the face-off usually pits the warm and cool sisters.
- Axis answers against the face-off: the face-off wins, with lower confidence.
- Can't tell throughout: the leader by distance stands at confidence 0.15, and the app says it could not separate the two.

**Her choices contradict the photo.** The choices win outright, because the photo is never mixed into an axis she answered. The reveal says so. Contradicting it on both temperature and chroma, or preferring the clash, retires it.

**Redo.** The same photo and the same choices always give the same result. A second session may differ: keep the latest, show both, never average.

## 5. The drape sequence

### 5.1 Stage rules

- **The cape.** The session opens on a neutral grey, LCh 60/0/180 `#919191`, for 1.5 s and returns to it for 0.3 s between rounds, so the eye resets.
- **One by one.** Each round is a stack under her chin. A drape flips away (0.6 s) to show the next (2.4 s look). She can put one back to compare, then picks the one that makes her glow, or "Can't tell".
- **Cue line**, every round: "Look at your face, not the fabric: under your eyes, your jawline, how even your skin looks, the whites of your eyes, and whether the colour arrives before you do." These are the cues analysts name, including the ones they use on deeper skin.
- **Order.** Options are listed along their scale (cool to warm, lighter to deeper, soft to bright). The app shows them in a per-session seeded order, never ordered by the photo, so always taking the top drape cannot steer anyone. The opener is the exception: the clash goes first.
- **The app's guess** appears only after she picks, as one line ("We thought so too." / "Interesting, you saw something the photo didn't."). Value rounds and face-offs never have a guess.
- **No simulated glow.** The face is never tinted or relit per drape. An effect driven by the app's own prediction would answer the question for her.

### 5.2 How every drape is built

```
M (personal mid)   = 55 + 0.25 × (skin L* − 55)             49 at skin L* 30, 53 at 46, 62 at 82
guard(L)           = if |L − skin L*| < 7: move it to skin L* ± 7 (the side it was on; the other side if that leaves 14...93)
                     then clamp to 14...93
clear of the skin  = if the drape is within ΔE 12 of her measured skin, step its L* 2 at a time away from the skin until it is not
Cmax(L, h)         = the most chroma sRGB can show at that lightness and hue
```

Rules every round follows:

1. **One variable.** Temperature options share L* and C* and differ in hue. Value options share hue and relative vividness and differ in L*. Chroma options share hue and L* and differ in C*.
2. **Clear of her skin.** Every drape is at least ΔE 12 from her skin. Value and chroma rounds use hue families away from skin's own hue (blue, violet, green, teal, cool pink, plum), because the soft or deep versions of reds, oranges and browns are skin colours and would merge with deeper skin.
3. **Clearly different.** Options shown together are at least ΔE 10 apart; in the soft-or-bright rounds, where ΔE compresses chroma, at least ΔE 7 and 14 C* apart. Face-off pairs are at least ΔE 10 apart.
4. **The same for everyone.** No option appears or disappears with depth.

The JSON holds each round's options built for four example depths (`optionsByBand`). The app should build them from the recipe (`drapes.recipe`) at her exact skin L*; the stored sets are test vectors and a fallback.

### 5.3 Round by round

Worked colours are for skin L* 46 (the "deep" band anchor), written name L*/C*/h hex.

**Round 0. `opener`: "Watch what colour can do."** 4 or 5 flips. No pick needed.

Teaches what a clash looks like next to colours that sit with her, so every later round has a reference. This is the shock, then the relief.

*Called shot* (the photo has something to say). The clash flips first and holds 4 s, then three colours that suit, lighter to deeper. The clash is wrong on two axes at once, so it still fights if the photo has one axis wrong.

| The photo says | Clash | Suits |
|---|---|---|
| olive | tangerine | balanced |
| warm side (pT ≥ +0.4), pC < +0.2 | electric fuchsia (cool and loud) | warm |
| warm side, pC ≥ +0.2 | greyed lilac (cool and greyed) | warm |
| cool side (pT ≤ −0.4), pC < +0.2 | tangerine (warm and loud) | cool |
| cool side, pC ≥ +0.2 | mustard khaki (warm and muted) | cool |
| balanced, pC ≤ −0.4 | acid lime (loud and sharp) | balanced |
| otherwise, or undertone not stated | *two extremes*: tangerine, then electric fuchsia | balanced |

*Two extremes* (the photo is balanced or unsure). "One of these will probably fight you. Watch your face." Tangerine, then electric fuchsia, then the three balanced suits. The shock comes from her own comparison and nothing is guessed.

Clashes: electric fuchsia 54/84/350 `#F2169D`; greyed lilac 74/14/308 `#BDB2CA`; tangerine 66/82/60 `#F97F0E`; mustard khaki 61/41/90 `#A99149`; acid lime 84/88/115 `#B6E118`. The same for everyone.

Suits sit at guard(M + 22), guard(M − 3) and guard(M − 22), at 45%, 65% or 90% of Cmax (pC ≤ −0.4, between, pC ≥ +0.4), capped at C* 70. They lean on hues analysts treat as kind to most people, so they still flatter when the photo is off.

Suits at skin L* 46, 65% of the gamut:

| Side | Lighter | Middle | Deeper |
|---|---|---|---|
| warm | aqua 75/29/188 `#6EC7BE` | coral red 53/66/38 `#D9523B` | pine green 31/26/150 `#275134` |
| cool | sky blue 75/26/265 `#96BBE6` | rose red 53/54/5 `#D15279` | grape 31/56/318 `#692D84` |
| balanced | aqua 75/27/200 `#6FC6C8` | spiced rose 53/56/22 `#D5525D` | blue-violet 31/58/300 `#3F3C98` |

A link reads "Actually, the first one was my favourite." Choosing it retires the photo prior: "Good. Your eyes outrank our photo, so we'll start fresh." The line about the clash is always about the colour: "This fuchsia is cool and loud: watch whether it arrives before you do."

**Round 1. `metals`: "Are you a gold girl or a silver girl?"** 3 flips.

Teaches which metal melts into her skin and which sits on top of it. A first, light reading of temperature (weight 0.5 against 2.25 for the temperature drapes): theatre plus one clue. Drawn as metallic cloth, large, not jewellery-sized.

| Skin L* | Gold | Silver | Rose gold |
|---|---|---|---|
| 82 | polished yellow gold 74/58/87 `#D9B147` | polished silver 80/3/262 `#C3C7CC` | rose gold 66/25/43 `#CB9483` |
| 66 | polished yellow gold 74/58/87 `#D9B147` | polished silver 80/3/262 `#C3C7CC` | rose gold 82/25/42 `#F9BFAE` |
| 46 | polished yellow gold 74/58/87 `#D9B147` | polished silver 80/3/262 `#C3C7CC` | rose gold 68/25/42 `#D09989` |
| 28 | polished yellow gold 74/58/87 `#D9B147` | polished silver 80/3/262 `#C3C7CC` | rose gold 68/25/42 `#D09989` |

The same three for everyone. "Both look good" is an answer and means balanced. A metal that would sit on her skin is moved in lightness until it is ΔE 12 clear (rose gold is almost exactly typical skin at L* 66, so it is shown lighter there). Ask which makes her skin glow, never which she owns: gold preference is partly habit.

**Round 2a. `temp.poles`: "Warm or cool?"** 2 flips.

The analyst's red test, two poles: a warm coral red (h 40) against a cool raspberry pink (h 356), same L* = guard(clamp(M − 3, 44, 56)), same C* 56.

| Skin L* | Warm | Cool |
|---|---|---|
| 82 | coral red 56/56/40 `#D6644A` | raspberry pink 56/56/356 `#DA588F` |
| 66 | coral red 55/56/40 `#D26147` | raspberry pink 55/56/356 `#D6558C` |
| 46 | coral red 53/56/40 `#CD5C43` | raspberry pink 53/56/356 `#D15087` |
| 28 | rust 45/56/40 `#B54831` | raspberry 45/56/356 `#BA3A73` |

**Round 2b. `temp.strength`: "How warm?" / "How cool?" / "Which way do you lean?"** 3 flips.

The same question in a second family: one green ladder, one L* = guard(clamp(M + 6, 54, 66)), one C* (92% of the smallest Cmax on the ladder, at most 40), hue only.

| Step | fully cool | cool | cool-leaning | balanced | warm-leaning | warm | fully warm |
|---|---|---|---|---|---|---|---|
| T | −1 | −0.7 | −0.4 | 0 | +0.4 | +0.7 | +1 |
| Hue | 194 | 180 | 164 | 146 | 126 | 112 | 98 |

After warm she sees cool-leaning, warm-leaning and fully warm. After cool: warm-leaning, cool-leaning, fully cool. After can't tell: cool, balanced, warm. Teaches whether she is fully warm or cool, or leans.

At skin L* 46: bright turquoise 59/33/194 `#269D9A`; soft jade 59/33/179 `#3A9D8C`; sea green 59/33/164 `#4F9C7D`; meadow green 59/33/146 `#65996C`; soft fern 59/33/126 `#7C965E`; grass green 59/33/112 `#8B9257`; khaki gold 59/33/98 `#998E54`.

**Round 2c. `temp.tiebreak`: "One more look: which is kinder to your face?"** 2 flips, only when the second look is needed (4.5).

The two extremes, orange (h 58) against fuchsia (h 348), at L* = guard(clamp(M + 8, 56, 68)) and one shared C* (at most 66).

| Skin L* | Warm | Cool |
|---|---|---|
| 82 | apricot orange 68/59/58 `#EF8D4B` | fuchsia pink 68/60/348 `#FD78BE` |
| 66 | pumpkin 59/66/58 `#D97328` | fuchsia pink 59/66/348 `#EA56A8` |
| 46 | pumpkin 61/66/58 `#DE772C` | fuchsia pink 61/66/348 `#EF5BAD` |
| 28 | pumpkin 56/66/58 `#D06C20` | electric fuchsia 56/66/348 `#E24EA0` |

**Round 3a. `value.triad`: "Lighter or deeper?"** 3 flips.

One hue in three depths: guard(M + 25), guard(M), guard(M − 25). The hue follows her temperature so far (e.T ≤ −0.2 blue h 282; e.T ≥ +0.2 green h 145; otherwise violet h 312). C* is 70% of Cmax, at most 45, so each depth is equally clean for its lightness. Teaches whether lighter colours light her face or float in front of it, and whether deeper colours enrich her or weigh on her. The app never has a guess in this round.

| Her temperature so far | Lighter | Middle | Deeper |
|---|---|---|---|
| cool (blue) | soft sky 78/24/282 `#B2BFEC` | cornflower 53/45/282 `#567DCA` | soft navy 28/29/282 `#2A416D` |
| balanced (violet) | dusty lilac 78/31/312 `#D3B5EC` | amethyst 53/45/312 `#956EB8` | grape 28/45/312 `#543175` |
| warm (green) | spring green 78/45/145 `#86D18F` | meadow green 53/45/145 `#448E50` | forest green 28/29/145 `#204A27` |

How the ladder moves with her depth:

| Skin L* | Personal mid | Lighter | Middle | Deeper |
|---|---|---|---|---|
| 82 | 62 | icy lilac 89/16/312 `#EADAF6` | wisteria 62/45/312 `#AD84D1` | purple 37/45/312 `#6A468D` |
| 66 | 58 | pale lilac 83/24/312 `#DDC5F0` | wisteria 58/45/312 `#A27AC5` | grape 33/45/312 `#603D82` |
| 46 | 53 | dusty lilac 78/31/312 `#D3B5EC` | amethyst 53/45/312 `#956EB8` | grape 28/45/312 `#543175` |
| 28 | 48 | lilac 73/38/312 `#CAA6E8` | amethyst 48/45/312 `#8962AB` | blackberry 21/45/312 `#432264` |

Everyone gets one drape near her own depth and two away from it, so no depth is structurally favoured. On skin L* 82 the lighter drape must clear the skin by 7 L*, which is why it is paler there.

**Round 3b. `value.refine`: "And between these two?"** 2 flips, in a second hue family (cool: jade h 172; balanced: teal h 205; warm: plum h 338).

After lighter: lighter (M + 25) against middle (M). After middle: a bit lighter (M + 15) against a bit deeper (M − 15). After deeper: middle against deeper (M − 25). Teaches whether light or deep is her main trait or only a lean.

| Her temperature so far | Lighter | A bit lighter | Middle | A bit deeper | Deeper |
|---|---|---|---|---|---|
| cool (jade) | mint 78/38/172 `#69D3B5` | light jade 68/34/172 `#5AB59C` | jade 53/28/172 `#438B77` | deep emerald 38/22/172 `#2D6253` | bottle green 28/18/171 `#20493D` |
| balanced (teal) | light aqua 78/30/205 `#6DCFD6` | soft blue-teal 68/27/204 `#5CB2B8` | dusty teal 53/22/205 `#46898E` | deep teal 38/17/206 `#2F6064` | deepest teal 28/14/206 `#21474A` |
| warm (plum) | pale orchid 78/32/338 `#EDADD7` | orchid pink 68/45/338 `#E089C4` | warm orchid 53/45/338 `#B6629C` | warm plum 38/45/338 `#8C3B75` | plum 28/41/338 `#6D255A` |

**Round 4a. `chroma.triad`: "Soft or bright?"** 3 flips.

One hue at one L*, three chromas: 28%, 60% and 100% of min(Cmax, 78), the soft one never below C* 14. The L* is the level she just chose: guard(M + 16) when e.V ≤ −0.4, guard(M − 16) when e.V ≥ +0.4, otherwise guard(M). The hue is, among her temperature side's candidates (cool: 352, 305, 165, 282; balanced: 322, 148, 282, 352; warm: 128, 338, 110, 185), the one with the most room at that L*, skipping any within 50° of her skin's hue. Teaches whether blended colour looks effortless on her or faded, and whether clear colour makes her eyes stand out or shouts over her.

| Side, level | Soft | Middle | Bright |
|---|---|---|---|
| cool, lighter | greyed lilac 69/16/306 `#AEA3C0` | lavender 69/35/305 `#B39EDC` | rich lavender 69/59/305 `#B696FF` |
| cool, middle | mauve rose 53/22/352 `#A07184` | warm orchid 53/47/352 `#C35C8B` | electric fuchsia 53/78/352 `#EA2694` |
| cool, deeper | smoky grape 37/22/304 `#5C5173` | violet 37/47/305 `#5F4A95` | blue-violet 37/78/305 `#593EBF` |
| balanced, lighter | lilac 69/22/322 `#BC9EC0` | light orchid 69/46/322 `#D191DC` | rich orchid 69/77/322 `#E97CFF` |
| balanced, middle | dusty mauve 53/22/322 `#927596` | amethyst 53/47/322 `#A568B1` | bright amethyst 53/78/322 `#BB50D2` |
| balanced, deeper | smoky plum 37/22/322 `#684D6C` | grape 37/47/322 `#7A3F85` | purple 37/78/322 `#8D1FA5` |
| warm, lighter | celadon 69/22/128 `#9BAE88` | apple green 69/46/128 `#89B463` | leaf green 69/78/128 `#6BBB28` |
| warm, middle | dusty mauve 53/22/338 `#9B738D` | orchid 53/47/338 `#B8609E` | electric fuchsia 53/78/338 `#DA39B2` |
| warm, deeper | smoky plum 37/20/337 `#6E4C63` | plum 37/42/338 `#873B71` | warm magenta 37/71/338 `#A30083` |

**Round 4b. `chroma.refine`: "And between these two?"** 2 flips.

After soft: 28% against 60%. After middle: 42% against 85%. After bright: 60% against 100%. In a second family: the next-best candidate at least 40° of hue away with Cmax of at least 50 at that L*; when sRGB has no such room (light, cool colours mostly), the first family again.

| Side, level | Soft (28%) | A bit softer (42%) | Middle (60%) | A bit brighter (85%) | Bright (100%) |
|---|---|---|---|---|---|
| cool, lighter | mauve pink 69/16/352 `#C29EAC` | cool pink 69/24/353 `#CF99AE` | orchid pink 69/34/352 `#DE91B1` | rose pink 69/48/352 `#F384B5` | fuchsia pink 69/57/352 `#FF7CB8` |
| cool, middle | dusty violet 53/21/304 `#85799D` | soft violet 53/33/305 `#8875AD` | iris 53/47/305 `#8A71C1` | bright amethyst 53/66/305 `#8A6BDD` | bright iris 53/78/305 `#8966EE` |
| cool, deeper | rose brown 37/18/352 `#714C5B` | plum rose 37/27/352 `#7C455D` | berry 37/39/352 `#8B3B60` | deep fuchsia 37/55/352 `#9E2364` | deep raspberry 37/65/352 `#A90067` |
| balanced, lighter | celadon 69/21/148 `#8EB093` | sea-mist green 69/31/148 `#7FB489` | spring green 69/45/148 `#69B97C` | apple green 69/63/148 `#40BE68` | bright apple green 69/74/148 `#00C15C` |
| balanced, middle | smoky blue 53/18/281 `#747E9D` | slate blue 53/28/282 `#6D7EAD` | cornflower 53/40/282 `#5F7DC1` | electric blue 53/56/282 `#3E7EDD` | azure 53/66/282 `#007EEE` |
| balanced, deeper | smoky navy 37/14/281 `#4F566C` | soft navy 37/21/282 `#4A5678` | soft sapphire 37/30/282 `#405686` | royal blue 37/43/282 `#28569A` | lapis 37/50/282 `#0056A6` |
| warm, lighter | mauve pink 69/19/338 `#C29DB5` | orchid pink 69/29/338 `#CF97BC` | light orchid 69/41/338 `#DE8EC4` | fuchsia pink 69/58/338 `#F380D0` | bright orchid 69/68/338 `#FF75D7` |
| warm, middle | soft moss 53/20/127 `#748463` | soft fern 53/30/128 `#6D8655` | fern green 53/43/128 `#638942` | vivid green 53/60/128 `#538D23` | leaf green 53/71/128 `#468F00` |
| warm, deeper | ivy green 37/15/127 `#4F5A43` | soft ivy green 37/23/128 `#4A5C39` | moss green 37/33/128 `#435E2B` | forest green 37/46/128 `#376115` | olive green 37/54/128 `#2E6200` |

**Round 4c. `olive`: "Clear or softened?"** 2 flips, only with an olive reading (4.5).

The same warmth, clear (C* 52, h 62) against softened and greened (C* 30, h 88), at guard(M + 10). It shapes her palette, not her season.

| Skin L* | Clear | Softened |
|---|---|---|
| 82 | apricot 72/52/62 `#EF9D5C` | soft gold 72/30/88 `#C5AD79` |
| 66 | apricot 73/52/62 `#F3A05F` | soft gold 73/30/89 `#C8B17C` |
| 46 | ginger 63/52/62 `#D48546` | khaki gold 63/30/87 `#AC9562` |
| 28 | ginger 58/52/62 `#C67A3B` | khaki gold 58/30/89 `#9F8A57` |

**Round 5. `faceoff.1` to `faceoff.3`: "It's between these two."** 2, 4 or 6 flips.

Her two closest seasons in their own colours, one matched pair at a time, best of three, alternating which season flips first. Each pair is the *same role* in both palettes, so it is a like-for-like look: one from the reds (red, pink or the brightest accent), one from the cools (green, teal, blue or purple), one from the yellows and neutrals (yellow, earth or the middle neutral), most different pair first. Where the two seasons' colours for a role are under ΔE 10 apart, both are pushed along the line between the seasons (by 0.25, 0.5 … of their difference) until they reach 10: a test drape is for accuracy, and the palette shows the real colours afterwards. 13 of the 198 stored pairs needed a push, across 6 of the 66 season pairings, all between close neighbours. All 66 pairs are precomputed in `drapes.faceOffs`.

| Face-off | Pair 1 | Pair 2 | Pair 3 |
|---|---|---|---|
| Deep Autumn vs Deep Winter | brightest accent: warm red 44/71/35 `#C42D27` vs raspberry 44/70/357 `#C81070` (ΔE 22.0) | yellow: mustard 62/53/86 `#B59133` vs lemon 86/56/97 `#EBD86B` (ΔE 19.1) | green †: forest green 30/40/131 `#284F13` vs pine green 29/28/162 `#084E36` (ΔE 11.5) |
| Light Spring vs Light Summer | brightest accent: bright coral 68/55/35 `#FD826F` vs rose pink 68/54/357 `#FC7CAD` (ΔE 19.4) | middle neutral: warm stone 70/11/72 `#B9A898` vs dove grey 70/4/276 `#A8ABB3` (ΔE 12.9) | blue: bright sky blue 68/48/263 `#3DADFA` vs periwinkle 69/39/281 `#8BA8EE` (ΔE 12.4) |
| Soft Summer vs Soft Autumn | brightest accent: mauve rose 57/37/358 `#C4708D` vs spiced coral 55/43/34 `#C7695C` (ΔE 15.5) | yellow: primrose 86/27/97 `#E4D7A4` vs khaki gold 66/32/87 `#B79E67` (ΔE 15.0) | blue †: smoky blue 51/26/285 `#6D78A5` vs steel blue 47/26/258 `#40749A` (ΔE 12.0) |
| Cool Winter vs Bright Winter | earth †: mulberry brown 34/33/15 `#813944` vs brick red 42/48/39 `#A44734` (ΔE 14.1) | green †: deep emerald 40/31/170 `#0F6A54` vs emerald 48/47/154 `#15834E` (ΔE 11.6) | red †: raspberry red 42/66/8 `#BF1556` vs geranium 50/79/21 `#E91C4D` (ΔE 11.5) |
| Warm Spring vs Bright Spring | purple †: warm orchid 51/56/338 `#BE539F` vs vivid violet 39/81/324 `#9B1CAB` (ΔE 15.0) | earth †: camel 55/33/68 `#A77A4E` vs sienna 43/48/56 `#9C5324` (ΔE 14.0) | red †: orange-red 61/66/44 `#EF6C45` vs bright red 51/88/32 `#F01C2F` (ΔE 13.2) |
| Cool Summer vs Soft Summer | earth †: antique rose 57/22/15 `#B07A7F` vs rose mink 47/14/41 `#876A62` (ΔE 13.0) | green †: sea green 60/38/171 `#37A386` vs eucalyptus 51/23/154 `#588267` (ΔE 12.6) | red †: peony 62/45/8 `#E1748C` vs soft cranberry 52/28/21 `#AB6A6C` (ΔE 12.3) |
| Warm Spring vs Warm Autumn | red: orange-red 60/70/42 `#F0633F` vs rust red 44/42/42 `#A1513B` (ΔE 17.6) | green: leaf green 58/59/126 `#65992F` vs moss green 42/35/126 `#516C33` (ΔE 17.3) | earth: teak 53/35/66 `#A57447` vs walnut 38/21/67 `#6F533A` (ΔE 15.9) |

† pushed apart for the test.

One pair is enough when the leader was clearly ahead and she confirms it. If a face-off drape falls within ΔE 12 of her skin, use the next role in its group.

### 5.4 The reveal

1. "And your season is…" then **"You're a Deep Winter."** and the tagline.
2. A victory lap: six of her palette's colours flow under her chin at 0.5 s each, starting with drapes she picked herself.
3. Her three answers in her own words; confidence in words (4.7); the runner-up as "with a little Cool Winter in you".
4. The opener's clash again, under "Ones to skip", with one line about the colour.
5. Her metal: "Silver girl it is!", with her season's best metal and finish beside it.
6. Only now, the photo's guess and whether her eyes agreed: "The photo guessed Deep Autumn; your eyes said Deep Winter, and your eyes win."
7. A plain line: "This comes from your own choices on a screen. It hasn't been checked against an in-person draping."

### 5.5 Length and timing

| Round | Flips |
|---|---|
| Opener | 4, or 5 with two extremes |
| Metals | 3 |
| Temperature | 5, plus 2 for the second look |
| Value | 5 |
| Chroma | 5 |
| Olive check | 0 or 2 |
| Face-off | 2, 4 or 6 |
| **Total** | **24 to 33 (mean 26.9 in simulation)** |

At 3.0 s a flip, a 4 s hold on the clash, 6 s a pick (8 to 12 picks) and 15 s for the reveal: about **2:20 to 3:12, median 2:35**. Flipping back to compare adds to that.

## 6. Palettes

### 6.1 How every colour is generated

Nothing is taken from a published fan or palette image. A season's colours follow from its three coordinates:

- **Value centre** L* = 55 − 20 V. **Spread** S = 16 + 4 C + 3 V (the half-range of the core colours' lightness; Winters and Brights carry the most contrast, Lights and Softs the least).
- **Core colours**, one per slot: L* = clamp(centre + offset × S, 18, 90); C* = base × e^(0.55 C), kept inside 95% of the sRGB edge; hue between the slot's neutral point and its warm or cool pole at position sign(T) × |T|^0.75.

| Slot | Cool hue | Neutral | Warm hue | Base C* | Offset |
|---|---|---|---|---|---|
| red | 10 | 27 | 42 | 52 | −0.2 |
| pink | 348 | 8 | 32 | 44 | +0.6 |
| yellow | 102 | 92 | 82 | 56 | +1.0 |
| green | 168 | 146 | 126 | 44 | −0.3 |
| teal | 218 | 200 | 185 | 34 | +0.1 |
| blue | 288 | 273 | 255 | 46 | −0.5 |
| purple | 304 | 318 | 336 | 44 | −0.8 |
| earth | 18 | 50 | 66 | 26 | −0.6 |

  Yellow only exists light on the cool side (a deep cool yellow is an olive): its L* is at least 62 for T ≥ +0.4, rising to 86 for T ≤ −0.4, and it loses up to 40% of its chroma toward T = −1.
- **Neutrals** (5): a light, a mid-light, a middle and a deep neutral, tinted to the season's temperature (warm: creams, tans and browns at hues 90 to 55; cool: greys at hue 262 + 30 (1 + T)), plus one coloured neutral: a navy for cool seasons, a warm navy for Springs, an olive for Autumns. Winters get white and black; Light seasons' deepest neutral stays above L* 38.
- **Accents** (3): a jewel (teal for Springs and Autumns, blue for Summers, purple for Winters; deep and rich, or for the two Deep seasons a jewel that glows above their deep core colours); the palette's brightest colour (red for warm seasons, pink for cool, half a chroma step up); a light accent (icy for Winters, a pastel for Summers and Springs, a soft gold for Autumns).
- **Skip** (3), each from the opposite of the season's main traits: (1) both main traits flipped, the season's clash; (2) temperature alone flipped to the far pole at the season's own depth and chroma; (3) the other main trait flipped. Each is at least 25° of hue or 15 C* from every core colour.

The exact rules, with every constant, are in `generate_season_palettes.py`; the constants are also in the JSON (`paletteModel`, `slots`).

How the generated palettes measure up (mean of the eight core colours; warmth is the hue's position between its slot's neutral point and pole):

| Season | Mean L* | Mean C* | Warmth |
|---|---|---|---|
| Light Spring | 73.7 | 43.8 | +0.54 |
| Warm Spring | 61.5 | 51.4 | +1.00 |
| Bright Spring | 55.3 | 60.2 | +0.49 |
| Light Summer | 74.0 | 35.2 | -0.54 |
| Cool Summer | 63.1 | 35.2 | -1.01 |
| Soft Summer | 57.2 | 25.4 | -0.48 |
| Soft Autumn | 52.9 | 25.4 | +0.48 |
| Warm Autumn | 45.6 | 34.3 | +1.01 |
| Deep Autumn | 34.4 | 37.4 | +0.56 |
| Deep Winter | 37.0 | 41.8 | -0.56 |
| Cool Winter | 47.8 | 50.9 | -0.99 |
| Bright Winter | 52.8 | 56.1 | -0.50 |

### 6.2 The twelve palettes

Reference colours, before personalising for depth. Core order: red, pink, yellow, green, teal, blue, purple, earth. Accent order: jewel, brightest, light.

**Light Spring** (Light + Warm). "Light, fresh and gently warm, like peach blossom in morning sun."
- Neutrals: ivory 95/8/90 `#F7F0E2`; warm sand 86/9/83 `#E1D6C6`; warm stone 70/11/72 `#B9A898`; warm taupe 42/8/54 `#6E6059`; light navy 38/31/267 `#295D8B`
- Core: salmon 72/45/35 `#FC9584`; blush pink 84/23/21 `#FDC2C2`; butter yellow 89/38/86 `#FEDD99`; spring green 71/53/135 `#7BBD66`; light turquoise 76/41/192 `#33D1CB`; bright sky blue 68/48/263 `#3DADFA`; light orchid 64/54/328 `#D17BCD`; clay 66/32/58 `#CD9572`
- Accents: jade teal 54/32/192 `#12908C`; coral 64/55/35 `#F07765`; pale blush 92/10/23 `#FEE2E1`
- Skip: deep berry 26/42/6 `#751839`; bubblegum pink 78/38/348 `#FDA7D0`; soft black 12/3/291 `#1F1F23`

**Warm Spring** (Warm + Bright). "Golden, clear and lively, like a sunny afternoon."
- Neutrals: ivory 95/11/90 `#FAF0DC`; sand 83/16/81 `#E0CDB3`; fawn 68/19/72 `#BDA185`; bark 24/13/54 `#493429`; marine blue 36/32/268 `#1B5888`
- Core: orange-red 60/70/42 `#F0633F`; salmon 73/42/32 `#FC998D`; golden yellow 80/76/82 `#FBBC2A`; leaf green 58/59/126 `#65992F`; turquoise 65/38/185 `#21AFA2`; cerulean 54/38/255 `#1E8AC1`; warm magenta 49/60/336 `#B94BA0`; teak 53/35/66 `#A57447`
- Accents: ocean teal 41/28/186 `#0A6C64`; coral 69/57/42 `#FD8665`; pale blush 88/17/31 `#FED3CD`
- Skip: greyed lilac 66/14/310 `#A89CB4`; peony 67/56/4 `#FD759D`; soft black 12/3/291 `#1F1F23`

**Bright Spring** (Bright + Warm). "Vivid, sparkling and warm-leaning, like tropical flowers and bright water."
- Neutrals: warm white 97/3/91 `#F8F5EF`; stone 81/9/84 `#D1C7B8`; greige 63/10/73 `#A59687`; black-brown 14/7/56 `#2C211B`; marine navy 25/29/268 `#003F68`
- Core: scarlet 53/90/34 `#F6252B`; coral pink 69/49/20 `#FB848C`; golden yellow 77/75/87 `#E6B81C`; vivid green 51/73/136 `#198D0F`; bright turquoise 59/34/193 `#1D9E9A`; bright blue 47/39/264 `#1A75B0`; deep orchid 41/76/327 `#A327A7`; sienna 45/45/58 `#9E5A2B`
- Accents: deepest teal 31/22/193 `#065351`; hot coral 63/67/35 `#FC6958`; pale blush 88/16/19 `#FED2D3`
- Skip: greyed lilac 66/14/310 `#A89CB4`; hot pink 61/70/356 `#FC529E`; clay rose 57/20/34 `#AB7E76`

**Light Summer** (Light + Cool). "Light, airy and gently cool, like sea glass under a pale sky."
- Neutrals: soft white 94/3/278 `#EDEFF5`; pale grey 86/4/280 `#D5D7DE`; dove grey 70/4/276 `#A8ABB3`; flint grey 48/3/275 `#707277`; soft navy 40/23/284 `#515D83`
- Core: strawberry pink 73/42/18 `#FC959D`; pastel pink 82/27/357 `#FDBAD0`; pale lemon 87/39/97 `#EADA90`; light jade 71/37/158 `#6EBF95`; light aqua 76/29/209 `#6BCAD5`; periwinkle 69/39/281 `#8BA8EE`; lavender 66/37/311 `#B292D2`; rose beige 68/22/33 `#CE9991`
- Accents: cornflower 54/56/282 `#3E80E0`; rose pink 68/54/357 `#FC7CAD`; icy periwinkle 88/18/281 `#D2DCFE`
- Skip: rust 42/50/46 `#A14929`; apricot 78/49/64 `#FBAF6E`; soft black 12/3/291 `#1F1F23`

**Cool Summer** (Cool + Soft). "Cool, calm and rosy, like roses in evening shade."
- Neutrals: soft white 95/3/262 `#ECF0F5`; pearl grey 79/4/260 `#BEC4CB`; pewter grey 59/6/260 `#878F98`; blue charcoal 33/4/267 `#494D53`; soft navy 40/23/284 `#525D82`
- Core: peony 60/42/10 `#D77387`; orchid pink 71/35/348 `#E496BC`; primrose 86/27/102 `#E0D9A5`; sea green 59/36/168 `#429E80`; soft blue-teal 64/27/218 `#50A8B9`; hyacinth 56/37/288 `#7684C4`; soft violet 52/35/304 `#8574AF`; antique rose 55/21/17 `#A9777A`
- Accents: ultramarine blue 46/53/288 `#4768C1`; fuchsia pink 64/51/348 `#E777B0`; icy periwinkle 87/20/288 `#D3D7FE`
- Skip: bright orange 66/83/58 `#FD7C11`; soft apricot 66/36/64 `#CC9466`; rust 42/50/46 `#A14929`

**Soft Summer** (Soft + Cool). "Soft, smoky and cool-leaning, like mist over water."
- Neutrals: soft white 94/3/284 `#EEEFF5`; dove grey 70/3/278 `#AAACB2`; mid grey 52/5/281 `#7B7D85`; charcoal 29/3/272 `#424448`; soft navy 38/18/284 `#515976`
- Core: soft cranberry 54/30/19 `#B36D71`; mauve pink 63/25/358 `#C3889B`; primrose 86/27/97 `#E4D7A4`; eucalyptus 53/26/156 `#56886B`; smoky teal 57/20/208 `#589399`; slate blue 50/26/280 `#6477A3`; dusty violet 46/25/311 `#7B668E`; rose mink 49/15/32 `#8E6C67`
- Accents: soft sapphire 40/38/281 `#3B5F9D`; mauve rose 53/37/358 `#B86582`; soft sky 78/20/280 `#B4C0E5`
- Skip: bright orange 66/83/58 `#FD7C11`; camel 58/33/64 `#B48259`; shocking pink 56/81/358 `#FC248E`

**Soft Autumn** (Soft + Warm). "Soft, mellow and warm-leaning, like late light on sand and sage."
- Neutrals: ivory 92/10/90 `#F0E7D5`; warm stone 69/9/82 `#B0A698`; mushroom 58/11/73 `#978879`; bark 26/7/54 `#473B35`; soft olive 44/18/103 `#6C694B`
- Core: dusty terracotta 52/30/35 `#AB6A5F`; dusty salmon 61/25/20 `#C18486`; khaki gold 66/32/87 `#B79E67`; soft moss 50/26/136 `#638059`; dusty teal 55/20/192 `#568E8B`; steel blue 48/27/265 `#4B759E`; dusty plum 44/25/327 `#815D80`; mink 47/15/56 `#84695A`
- Accents: deep teal 38/25/192 `#096562`; salmon terracotta 59/43/35 `#D37465`; buttermilk 85/26/87 `#E9D2A4`
- Skip: electric fuchsia 54/84/350 `#F2169D`; orchid 56/45/332 `#BA6DAD`; scarlet 54/93/35 `#FC212A`

**Warm Autumn** (Warm + Soft). "Golden, earthy and rich, like spice and turning leaves."
- Neutrals: cream 92/13/89 `#F3E7CF`; fawn 66/16/82 `#AE9D84`; soft tan 52/19/73 `#90775C`; deep umber 20/13/55 `#402C21`; soft olive 38/21/104 `#5C5A38`
- Core: rust red 44/42/42 `#A1513B`; salmon terracotta 56/36/32 `#C17268`; ochre 62/45/81 `#B99147`; moss green 42/35/126 `#516C33`; jade teal 49/27/185 `#2C8077`; petrol blue 39/30/256 `#13628B`; warm plum 34/36/336 `#783C69`; walnut 38/21/67 `#6F533A`
- Accents: deepest teal 30/23/185 `#055049`; tomato red 49/61/42 `#C34E31`; maize 85/36/82 `#F5CF91`
- Skip: electric fuchsia 54/84/350 `#F2169D`; deep rose 50/41/4 `#B75974`; icy blue 90/10/251 `#D2E5F4`

**Deep Autumn** (Deep + Warm). "Deep, warm and rich, like garnet, forest and old gold."
- Neutrals: ivory 92/10/90 `#F0E7D5`; greige 60/9/80 `#9A8F81`; warm taupe 40/11/72 `#6C5D4E`; black-brown 12/8/55 `#281D17`; deep olive 24/22/104 `#3C3B19`
- Core: deep brick 31/49/36 `#87281F`; brick rose 46/42/21 `#AE5056`; mustard 62/53/86 `#B59133`; forest green 30/42/135 `#1E5013`; deep teal 37/24/192 `#0E615E`; marine navy 26/25/264 `#0A4063`; aubergine 20/42/328 `#521752`; umber 24/25/60 `#523119`
- Accents: sea teal 48/28/193 `#1F7F7C`; warm red 44/71/35 `#C42D27`; maize 85/42/86 `#F3D084`
- Skip: icy pink 90/10/349 `#F4DCE6`; deep fuchsia 40/64/348 `#AF1C76`; greyed lilac 74/14/308 `#BDB2CA`

**Deep Winter** (Deep + Cool). "Deep, cool and striking, like jewels against midnight."
- Neutrals: optic white 98/1/271 `#F7F8FA`; pewter grey 60/4/278 `#8F9197`; charcoal 29/5/280 `#42444B`; black 6/1/290 `#131315`; navy 15/28/284 `#08254D`
- Core: deep ruby 31/55/18 `#920D32`; raspberry 47/54/357 `#BD4376`; lemon 86/56/97 `#EBD86B`; pine green 29/30/159 `#084E32`; peacock 37/22/211 `#0F6069`; bright navy 25/36/281 `#0B3B71`; deep purple 19/54/310 `#3B196A`; mahogany 23/32/32 `#5F231F`
- Accents: bright violet 45/76/310 `#854DCE`; deep fuchsia 40/65/357 `#B60D66`; icy periwinkle 90/13/281 `#DBE2FB`
- Skip: peach 80/34/58 `#F8B992`; golden brown 40/53/64 `#8F4D05`; tan 66/30/74 `#C09A6D`

**Cool Winter** (Cool + Bright). "Cool, crisp and clear, like snow under a bright blue sky."
- Neutrals: optic white 98/1/271 `#F7F8FA`; dove grey 70/5/268 `#A7ACB4`; steel grey 41/6/264 `#5B626B`; black 6/1/272 `#121315`; navy 18/31/284 `#0E2B57`
- Core: raspberry red 43/68/10 `#C61656`; fuchsia pink 59/59/348 `#E15EA4`; soft lemon 86/46/102 `#E2DA81`; deep emerald 41/33/168 `#106E55`; blue teal 49/28/217 `#178090`; cobalt 37/58/288 `#1754B2`; blue-violet 32/60/304 `#4C3A99`; mulberry brown 35/35/18 `#873B43`
- Accents: ultramarine 26/85/304 `#2A24AD`; fuchsia 49/79/348 `#DB1392`; icy periwinkle 90/13/288 `#DFE1FA`
- Skip: khaki gold 61/30/91 `#A5925E`; burnt orange 51/64/64 `#B76408`; camel 61/36/64 `#BE885B`

**Bright Winter** (Bright + Cool). "Vivid, clear and cool-leaning, like city lights on a clear night."
- Neutrals: optic white 98/1/271 `#F7F8FA`; light grey 77/3/278 `#BDBFC5`; flint grey 47/5/281 `#6D6F77`; black 6/1/272 `#131416`; midnight blue 23/34/284 `#153567`
- Core: cool red 49/76/18 `#E21B50`; peony 65/59/358 `#FB6EA4`; bright lemon 86/82/97 `#EED924`; emerald 47/44/157 `#147F51`; bright teal 55/30/209 `#1B919C`; bright sapphire 43/51/281 `#1A65B9`; purple 37/76/311 `#6F37B5`; brick red 41/45/34 `#9F4339`
- Accents: electric violet 30/100/311 `#5B08C1`; shocking pink 55/83/358 `#FB178C`; icy lilac 90/13/310 `#EADEF5`
- Skip: mustard khaki 61/40/90 `#A9914B`; pumpkin 57/70/64 `#CE710A`; smoky blue 53/20/281 `#727EA0`

Skip wording is always about the colour and kind: "Tangerine: its loud warmth pulls against your soft, cool palette. Lovely away from your face." Never a ban.

### 6.3 Metals

Convention, not data: the four pole seasons are one-sided; the eight leaning seasons wear both with a lean; finish follows chroma (polished for clear seasons, brushed or antique for soft ones). Nothing here depends on depth.

| Season | Best | Also works | Skip | Note |
|---|---|---|---|---|
| Light Spring | pale gold | rose gold, white gold | bronze, gunmetal | Light, polished gold leads; rose gold and white gold also sit lightly. Keep metals light and fine. |
| Warm Spring | polished yellow gold | copper, rose gold | polished silver, pewter | Bright yellow gold with a high polish; copper and warm rose gold also work. |
| Bright Spring | polished yellow gold | polished silver, rose gold | antique gold, pewter | High-shine yellow gold first, polished silver second: the shine matters more than the metal. |
| Light Summer | white gold | brushed silver, rose gold, pale gold | copper, bronze | White gold or light silver with a soft sheen; rose gold and a pale gold also work. |
| Cool Summer | brushed silver | white gold, rose gold | polished yellow gold, copper | Silver or white gold with a satin finish; a pale, pink-leaning rose gold also works. |
| Soft Summer | brushed silver | pewter, rose gold | polished yellow gold, copper | Brushed silver and pewter; rose gold bridges to the warm side. Matte beats mirror-bright. |
| Soft Autumn | brushed gold | rose gold, bronze, pewter | polished silver | Brushed or matte gold; rose gold, antique bronze and pewter also work as long as the finish is soft. |
| Warm Autumn | antique gold | copper, bronze | polished silver, white gold | Antique gold, copper and bronze: warm metals with a burnished finish. |
| Deep Autumn | antique gold | bronze, copper, pewter | polished silver, white gold | Rich antique gold, bronze and copper; a deep pewter can work too. |
| Deep Winter | polished silver | gunmetal, pewter, white gold | copper, bronze | Polished silver, gunmetal and pewter; a deep gold that is not very yellow can work beside cool colours. |
| Cool Winter | polished silver | white gold, gunmetal | polished yellow gold, copper | Polished silver, platinum and white gold with a crisp shine. |
| Bright Winter | polished silver | white gold, pale gold | antique gold, bronze | High-shine silver, platinum and white gold; a light, shiny gold is fine too. |

Metal swatches (flat base colours; each also has a highlight for drawing sheen): polished yellow gold `#D9B147`; pale gold `#DFC791`; brushed gold `#C7A762`; antique gold `#AF8B4A`; rose gold `#D09989`; copper `#BB7240`; bronze `#8B693B`; polished silver `#C3C7CC`; brushed silver `#A8ABAF`; white gold `#DEDDD7`; pewter `#878C90`; gunmetal `#555A60`.

Her own pick from the metals round is always shown first as "your pick". If it sits in her season's skip column, the note says how to wear it (finish and amount), never that she chose wrong.

### 6.4 Personalising a palette for the person

The season is fixed by now. Depth only moves the rung.

1. **Depth nudge.** Core and accent colours move by clamp(0.2 × (skin L* − 60), −7, +5) L*, chroma re-fitted to sRGB. White, black, the neutrals' ends and the skip colours do not move. A Light Summer with very deep skin wears the same colours about 6 L* richer, and they are still lighter than any Deep palette on anyone (tested: the gap is at least 24 L*).
2. **Tonal tag.** A palette colour within ΔE 12 of her skin stays, tagged "tonal on you: lovely away from the face, or with one of your accents near it".
3. **Order.** For skin below L* 44, list the colours furthest from her skin first.
4. **White and near-black** follow the season, never her depth.
5. **Olive variant** (she chose "softened" in the olive check, or skipped it and the photo's family is olive): hues from 40° to 95° lose 15% of their chroma; those from 40° to 70° turn 8° toward brick, those from 70° to 95° turn 10° toward ochre; bright orange joins the skip list; makeup hues stay at or below 40° with chroma × 0.9. Sources disagree on olive, so every number here is a guess to tune.
6. **Lightness spread** comes from the season (`contrast` in the JSON), never from the photo's raw contrast level.

### 6.5 Makeup families by depth band

The season sets hue (temperature) and clarity (chroma). The depth band sets how deep and how pigmented the colour must be to show. The four bands are how variants are stored; in the app, interpolate on her confirmed skin L* between the anchors so nothing jumps at a band edge.

| Band id | Anchor skin L* | ToneProfile depth levels |
|---|---|---|
| `fairLight` | 82 | very fair, fair, light, light-medium |
| `medium` | 66 | medium, medium-deep |
| `deep` | 46 | deep, very deep |
| `veryDeep` | 28 | extra deep, ultra deep |

Band ids are internal; the app shows ToneProfile's own depth names, and lists depths in no fixed light-first order.

**Rules.** Hue runs from a cool pole through a neutral point to a warm pole by T. Chroma = base × e^(rate × C) × the band's boost, at least the band's floor, at most a share of Cmax. Lightness = the band's anchor − per-value × V, so Light seasons sit at the lighter end of what shows on her and Deep seasons at the deeper end.

| Role | Hue (cool, neutral, warm) | L* by band | per V | Base C*, rate | Boost by band | Floor by band |
|---|---|---|---|---|---|---|
| Lips, natural | 12, 28, 46 | 66, 55, 42, 31 | 3 | 20, 0.30 | 1.0, 1.05, 1.2, 1.3 | 0, 0, 23, 25 |
| Lips, everyday | 352, 12, 36 | 59, 51, 41, 29 | 5 | 36, 0.35 | 1.0, 1.05, 1.2, 1.3 | |
| Lips, statement | 5, 22, 40 | 48, 45, 42, 39 | 5 | 60, 0.40 | 1.0, 1.05, 1.12, 1.18 | |
| Lips, deep | 345, 8, 32 | 36, 32, 26, 20 | 4 | 34, 0.30 | 1.0, 1.05, 1.15, 1.2 | |
| Blush, everyday | 355, 14, 42 | 74, 61, 44, 35 | 4 | 28, 0.35 | 1.0, 1.2, 1.6, 1.9 | 0, 24, 34, 42 |
| Blush, bolder | 348, 10, 36 | 68, 56, 40, 31 | 4 | 34, 0.35 | 1.0, 1.2, 1.55, 1.8 | 0, 28, 38, 46 |
| Eyes, lid | 335, 30, 75 | 86, 76, 60, 48 | 0 | 11, 0.30 | 1.0, 1.3, 1.9, 2.3 | |
| Eyes, shadow | 320, 350, 40 | 62, 50, 34, 22 | 3 | 22, 0.30 | 1.0, 1.1, 1.4, 1.7 | |
| Eyes, definer | 285, 330, 55 | 34, 26, 18, 12 | 0 | 12, 0 | | |
| Eyes, colour | the season's jewel hue | 58, 52, 46, 42 | 3 | 46, 0.50 | 1.0, 1.1, 1.2, 1.3 | |
| Liner, everyday | the season's deepest neutral | at most 30, 26, 16, 10 | | | | |
| Liner, colour | the season's jewel hue | 38, 38, 44, 48 | | up to 60 | | |

- **Warm shift.** Warm lip and blush hues turn toward red by max(T, 0) × (0°, 3°, 9°, 12°) by band: on deeper skin orange-browns sit too close to the skin's own hue.
- **Visibility pass.** Each colour must be at least its role's minimum ΔE from typical skin at the band (and from cooler, warmer, softer and more saturated skin): natural lip 8; everyday lip 10 to 12; statement lip 16; deep lip 16 to 12; blush 8 to 13; bolder blush 10 to 14; lid 5 to 8; shadow 10 (9 on the deepest band); definer and liner 14 to 10; colours 14. If a colour falls short, soft seasons turn the hue away from the skin first, then the lightness, then add chroma; other seasons add chroma first. So a soft season stays soft. In the stored variants the pass moved 18 of 432 colours (blush.everyday deep x2, blush.everyday fairLight x4, blush.everyday medium x3, eyes.lid fairLight x3, lips.natural deep x4, lips.natural medium x1, lips.statement deep x1): mostly everyday blush and natural lips, the colours that sit closest to skin's own.
- **On deeper bands** the lid shade is a mid-tone shimmer (rose pewter, bronze), never a pale frost; blush may sit lighter than very deep skin but is then far more pigmented; the colour liner gets lighter and brighter so it stands out.
- **Her own lips.** When lips were measured, the natural lip is the mean of the band value and (lower lip L* + 4). Two-tone lips keep ToneProfile's note; suggest an opaque formula with a liner in the deeper shade of the same family.
- **Never shown to anyone**: "no black liner", "skip bronzer", "no highlighter", "sheer only". Those are light-skin absolutes with no evidence on deep skin. Say what tends to show up, not what to avoid.

**Everyday lip; everyday blush**, for every season and band:

| Season | fairLight | medium | deep | veryDeep |
|---|---|---|---|---|
| Light Spring | strawberry 64/41/22 `#E17F81`; salmon pink 76/32/27 `#F6A7A2` | spiced rose 56/43/21 `#CC686D`; tea rose 65/38/25 `#DF8583` | soft raspberry 46/49/19 `#B74755`; terracotta rose 48/51/22 `#BF4C54` | cranberry 34/49/18 `#94263B`; crimson 39/59/21 `#AE263D` |
| Warm Spring | salmon terracotta 61/44/36 `#D87968`; warm coral 74/40/42 `#F69F86` | spiced coral 53/46/33 `#C46156`; terracotta 62/49/39 `#E27A63` | true red 43/53/27 `#B13E41`; deep coral 46/54/33 `#B8463D` | deep ruby 31/48/24 `#89222D`; deep brick 37/60/30 `#A52329` |
| Bright Spring | strawberry 60/51/22 `#E26A71`; salmon pink 74/34/25 `#F5A19E` | rose red 52/53/20 `#CD515E`; warm rose 62/48/24 `#E37374` | ruby 41/57/18 `#B32F48`; cool red 44/64/21 `#C42E46` | wine red 30/44/17 `#822034`; garnet 35/54/20 `#9E2238` |
| Light Summer | dusty rose 64/32/3 `#D28599`; petal pink 78/25/6 `#F0B0BD` | mauve rose 56/34/4 `#BE6F84`; mauve pink 65/30/5 `#D2899A` | soft berry 46/39/3 `#A8516B`; deep rose 48/41/5 `#B1546D` | cranberry rose 34/42/3 `#8B2E4E`; berry rose 39/48/6 `#A13456` |
| Cool Summer | cool mauve 61/31/352 `#C47F9C`; petal pink 76/24/354 `#E4AABF` | mauve rose 53/33/352 `#B06987`; rose pink 63/29/355 `#C7849D` | soft berry 43/38/352 `#9A4B6F`; berry rose 46/39/355 `#A55073` | mulberry plum 31/40/352 `#7D2A53`; berry 37/46/355 `#95305E` |
| Soft Summer | dusty rose 59/25/4 `#BA7E8C`; petal pink 74/19/7 `#DBAAB3` | antique rose 51/27/4 `#A66978`; dusty salmon 61/24/6 `#BE8490` | soft berry 41/30/4 `#904D5F`; soft berry rose 44/34/7 `#9D5163` | deep berry 29/33/3 `#732D43`; cranberry rose 35/42/7 `#8F324D` |
| Soft Autumn | antique rose 59/25/22 `#BA7E7E`; dusty blush 74/20/16 `#DBA9AC` | soft cranberry 51/27/20 `#A6686A`; dusty rose 61/24/14 `#BE8389` | rosewood 41/31/18 `#904C52`; soft raspberry 44/34/19 `#9D5157` | black cherry 29/33/16 `#722D37`; garnet 35/42/20 `#8E333D` |
| Warm Autumn | soft terracotta 57/32/36 `#BC776A`; salmon pink 72/24/33 `#DEA39A` | cinnamon rose 49/33/32 `#A86158`; clay rose 58/29/25 `#BC7876` | brick rose 39/38/27 `#934342`; brick red 42/38/27 `#9E4B49` | oxblood 27/41/24 `#762129`; wine red 33/46/30 `#8C2E2C` |
| Deep Autumn | soft cranberry 54/35/23 `#BB6A6B`; tea rose 70/27/26 `#DC9A96` | terracotta rose 46/37/21 `#A65458`; clay rose 57/33/25 `#C07472` | cranberry 36/42/19 `#913641`; garnet 40/43/23 `#9E3F45` | deep wine 24/40/18 `#6D1929`; wine red 31/50/21 `#8C1C2F` |
| Deep Winter | raspberry pink 54/41/3 `#C2637F`; rose petal 70/32/5 `#E395A7` | deep rose 46/43/3 `#AE4D6B`; mauve rose 57/38/6 `#C76E84` | cranberry rose 36/49/3 `#992A52`; deep raspberry 40/51/6 `#A73258` | deep wine 24/38/3 `#6B1937`; wine 31/48/6 `#8A1D44` |
| Cool Winter | raspberry pink 57/44/352 `#CA6A95`; cool pink 72/34/355 `#EA9AB8` | deep rose 49/46/352 `#B65281`; peony 59/41/354 `#CE7297` | deep fuchsia 39/52/352 `#A12F69`; berry rose 42/54/355 `#AF356E` | deep berry 27/42/352 `#741D4A`; rich berry 33/51/355 `#912057` |
| Bright Winter | hot pink 58/51/4 `#DE6488`; rose petal 74/36/6 `#F59BAF` | deep rose 50/54/4 `#CA4B74`; watermelon 61/48/6 `#E06E8B` | deep raspberry 40/54/4 `#AC2E5B`; raspberry 44/60/6 `#BE2B5E` | wine 28/42/4 `#7C1F40`; cranberry rose 34/51/7 `#98214A` |

**Worked example: Light Summer at every depth.** The hue family and gentleness hold; only depth and pigment move.

| Role | fairLight | medium | deep | veryDeep |
|---|---|---|---|---|
| lips, natural | dusty blush 69/18/21 `#CB9D9D` | antique rose 58/19/22 `#AE8080` | rosewood 45/23/21 `#915D5E` | mulberry brown 34/25/21 `#764143` |
| lips, everyday | dusty rose 64/32/3 `#D28599` | mauve rose 56/34/4 `#BE6F84` | soft berry 46/39/3 `#A8516B` | cranberry rose 34/42/3 `#8B2E4E` |
| lips, statement | rose red 53/53/15 `#D2546A` | soft raspberry 50/56/14 `#CC4862` | cool red 47/60/14 `#C83A5A` | raspberry red 44/63/15 `#C32A51` |
| lips, deep | plum rose 40/31/358 `#8C4961` | berry 36/33/357 `#833E58` | deep berry 30/36/358 `#772C4A` | mulberry 24/38/357 `#691B3D` |
| blush, everyday | petal pink 78/25/6 `#F0B0BD` | mauve pink 65/30/5 `#D2899A` | deep rose 48/41/5 `#B1546D` | berry rose 39/48/6 `#A13456` |
| blush, bolder | cool pink 72/30/1 `#E69CB1` | peony 60/36/360 `#CC7792` | raspberry 44/48/360 `#AD426A` | deep raspberry 35/55/0 `#9C1A54` |
| eyes, lid | pale blush 86/10/5 `#EBD1D6` | ballet pink 76/13/4 `#D4B3BA` | dusty salmon 60/19/6 `#B2858E` | soft cranberry 48/23/5 `#98636F` |
| eyes, shadow | mauve 65/20/337 `#B893AC` | dusty mauve 53/22/336 `#9A738E` | warm plum 37/29/336 `#77476A` | deep plum 25/34/337 `#5F2750` |
| eyes, definer | soft charcoal 34/12/309 `#554C5F` | smoky navy 26/12/310 `#433A4C` | soft ink 18/12/310 `#312939` | ink 12/12/310 `#241C2C` |
| eyes, colour | lake blue 61/40/281 `#7392D8` | rich cornflower 55/44/281 `#5D83CE` | electric blue 49/48/281 `#4374C4` | bright sapphire 45/51/281 `#296ABF` |
| liner, everyday | charcoal 30/3/272 `#45474B` | graphite 26/3/272 `#3C3E42` | black 16/3/273 `#26282C` | deep ink 10/4/284 `#1A1B20` |
| liner, colour | lapis 38/48/281 `#1659A6` | lapis 38/48/281 `#1659A6` | bright cobalt 44/53/281 `#1B68BF` | bright blue 48/56/281 `#1F72D0` |

On very deep skin her everyday lip is cranberry rose 34/42/3 `#8B2E4E` and her blush berry rose 39/48/6 `#A13456`. A Deep Winter on the same skin gets deep wine 24/38/3 `#6B1937` for the same lip: the same hue, about 10 L* deeper. That gap is the season; the rest is her depth.

The full set for every season and band is in `seasons[].makeup` in the JSON. No source gives depth-adapted makeup for deep skin in the Light and Soft seasons, so those variants are this project's own extrapolation from general makeup-artist advice.

## 7. Wording

**Rules**

1. "Deep", never "dark", about a person, her skin or her season. The app never shows another word for the Deep seasons.
2. A clashing colour is about the colour: "this one arrives before you do", "this one goes flat here", "this one fights your colouring". Never about her face, skin or features.
3. Never about a person: washed out, ashy, lifeless, dirty, muddy, sallow, dull, drab, flaw, problem, correct, fix, disadvantage.
4. Describe what a right colour does in terms that work at every depth: skin looks even and lit, eyes and the whites of the eyes look clearer, cheekbones and lips look more defined, her face arrives before the colour.
5. No colour is banned. "Ones to skip" always come with a way to wear them: away from the face, or paired with one of her accents.
6. Colour names are plain, lower-case words. Never in a colour name: dark, dull, muddy, dirty, ashy, ashen, drab, nude, flesh, skin, sallow. Browns are named after woods, earths and spices (walnut, umber, cinnamon), not coffee or chocolate, because food and drink names cluster on deep shades in beauty naming. A name is given by the colour alone, never by who will wear it.
7. A name never refers to two different colours within one season (wardrobe, metals and every makeup band together).
8. Spelling: colour, grey. The lip role is "natural", never "nude".
9. Depth levels use ToneProfile's names, are never food or drink words, and are not always listed light-first.
10. No accuracy claim, no percentage. Confidence is said in words.
11. In help text, map the names people have seen elsewhere: Warm = True, Bright = Clear, Soft = Muted. Say plainly that the twelve seasons are a styling convention, not a measurement.

**Taglines**

- **Light Spring**: Light, fresh and gently warm, like peach blossom in morning sun.
- **Warm Spring**: Golden, clear and lively, like a sunny afternoon.
- **Bright Spring**: Vivid, sparkling and warm-leaning, like tropical flowers and bright water.
- **Light Summer**: Light, airy and gently cool, like sea glass under a pale sky.
- **Cool Summer**: Cool, calm and rosy, like roses in evening shade.
- **Soft Summer**: Soft, smoky and cool-leaning, like mist over water.
- **Soft Autumn**: Soft, mellow and warm-leaning, like late light on sand and sage.
- **Warm Autumn**: Golden, earthy and rich, like spice and turning leaves.
- **Deep Autumn**: Deep, warm and rich, like garnet, forest and old gold.
- **Deep Winter**: Deep, cool and striking, like jewels against midnight.
- **Cool Winter**: Cool, crisp and clear, like snow under a bright blue sky.
- **Bright Winter**: Vivid, clear and cool-leaning, like city lights on a clear night.

## 8. What is unvalidated

Nothing in this document has been checked against real people. In order of how much it matters:

1. **A screen drape is not fabric.** A real drape reflects light onto the jaw; a coloured shape under a still photo only reproduces the side-by-side contrast. Whether on-screen picks match an in-person draping, at any depth, is untested. This is the largest risk.
2. **Her own eyes.** The whole design assumes a person can see which drape flatters her. Real clients often cannot at first, and people pick colours they like. No study tests this on deep skin.
3. **The photo.** A warm cast or underexposure, common with deep skin, makes every cool drape look foreign. Phone cameras read yellowness poorly and the error matters more on deep skin. The scan should refuse a strong cast.
4. **Season coordinates, axis weights and vote values.** Set from ordinal descriptions; no published numbers exist.
5. **Light picks on deep skin** may be "pop" picks (4.9). The guards are reasoned, not measured.
6. **Drape positions.** That the green ladder's hues sit at −1 … +1 on temperature, and that 28%, 60% and 100% of the gamut feel evenly spaced, are guesses.
7. **Makeup.** Which lip and blush L* and C* "show" in each band is reasoned from makeup-artist advice. Swatch colours are not products: formula changes what shows, and a deep shade can turn grey from its pigments alone.
8. **Metals lists and the olive variant.** Practitioner convention, and for olive the sources contradict each other.
9. **The typical-skin curve** used to keep drapes and makeup clear of the skin is ToneProfile's provisional reference, placed by eye.
10. **Display.** Everything is computed in sRGB; True Tone, Night Shift and brightness shift every drape. sRGB cannot show a bright teal, so Bright seasons' teals are weaker than fabric.
11. **Confidence** measures how consistent the session was, not how right the answer is.
12. **The simulation is circular.** Its synthetic people choose along the model's own axes, so it shows the logic keeps its promises, not that the promises are true of people.

The app should say so: the result is an estimate from her own choices on a screen, and a second look in daylight is worth having.

## 9. For implementers

### 9.1 The JSON, section by section

| JSON | Swift (current `Packages/Palette` names) |
|---|---|
| `seasons[].id`, `name`, `family` | `Season` raw value, `Season.name`, `SeasonFamily` |
| `seasons[].coordinates`, `contrast`, `tagline` | `SeasonDefinition.temperature / value / chroma / contrast / tagline` |
| `seasons[].dominantAxis`, `secondaryAxis` | new on `SeasonDefinition`; they pick the 1.4 / 1.0 / 0.7 axis weights |
| `seasons[].neighbours`, `sister`, `description`, `alsoKnownAs` | new on `SeasonDefinition` |
| `seasons[].colours.neutrals / core / accents / skip` | `SeasonColours.neutrals / mainColors / accents / avoid`, then `PersonalPalette.neutrals / mainColors / accents / avoid` |
| each colour `{id, name, hex, lab}` | `DrapeColor` (`lab` decodes straight into `LabColor`); `name` + `hex` is a `NamedSwatch` |
| `seasons[].metals.best[0]`, `.note` | `PersonalPalette.bestMetal`, `metalNote` |
| `seasons[].metals.alsoWorks`, `.skip` | new on `PersonalPalette` |
| `seasons[].makeup.lips[band]`, `.blush[band]` | `PersonalPalette.lipFamilies`, `blushFamilies` (pick or interpolate the band) |
| `seasons[].makeup.eyes[band]`, `.liner[band]` | new on `PersonalPalette` |
| `depthBands[].depthLevels` | `PersonalColorProfile.DepthLevel` raw values |
| `drapes.rounds[]` `id`, `question`, `teaches`, `dimension` | `DrapeRound.id / question / teaches / dimension` (`dimension` values are `DrapeDimension` raw values) |
| `drapes.rounds[].optionsByBand`, `drapes.recipe` | `DrapeOption.color`; build from the recipe at her skin L* |
| `drapes.rounds[].branches[].votes`, `cantTell` | replaces `undertoneVoteWeight`, `metalVoteWeight` and the hard-coded values in `SessionChoices` |
| `drapes.faceOffs["a|b"]` | the three `faceoff.N` rounds for that pair |
| `decision.*` | `SeasonDecision` |
| `personalisation`, `oliveVariant`, `makeupModel`, `paletteModel`, `slots` | `PaletteConfiguration` |
| `drapes.timing`, `drapes.cue`, `drapes.cape` | the app's draping UI |

### 9.2 The public API

| Call | Behaviour under this spec |
|---|---|
| `DrapingPlanner.plan(for:confirmedDepth:).opener` | Round 0 (5.3). Its options are the clash (id `opener.clash.<key>`, for example `opener.clash.tangerine`), or the two extremes, then `opener.suit.1` to `.3`. Choosing any id that starts `opener.clash` retires the prior. |
| `nextRound(for:confirmedDepth:choices:)` | Section 4.5. Round ids: `metals`, `temp.poles`, `temp.strength`, `temp.tiebreak`, `value.triad`, `value.refine`, `chroma.triad`, `chroma.refine`, `olive`, `faceoff.1`, `faceoff.2`, `faceoff.3`. |
| `DrapeChoice(roundID:chosenColorID:)` | Option ids as in the JSON (`temp.poles.warm`, `value.refine.bitLighter`, `faceoff.2.deepWinter`, `metal.yellowGold`). Reserved: `<roundID>.cantTell`, `<roundID>.skipped`. |
| `verdict(for:confirmedDepth:choices:)` | Sections 4.6 to 4.8: `season`, `runnerUp` (the other finalist), `confidence`, `reasons`, `basis`. |
| `predictedSeason(for:confirmedDepth:)` | `verdict` with no choices. Show it only at the reveal. |
| `palette(for:profile:confirmedDepth:)` | The season's JSON colours, personalised as in 6.4 and 6.5. |

The reference implementation of 4.2 to 4.7 is the Python in `validate_season_palettes.py` (functions `prior_of`, `state_of`, `rank`, `next_round`, `verdict`).

### 9.3 What should change in `Packages/Palette` as it stands

1. **`seasons.json`** is replaced by (or generated from) `season-palettes.json`. `SeasonColours.lipFamilies` and `blushFamilies` become per-band; add eyes and liner.
2. **`SeasonDecision`**: drop `priorTieBreak` (the photo is mixed 10% into an answered axis today; it must not be mixed at all), `valuePrior` (a deep lean from high contrast; value has no prior), `faceOffBelowMargin` (the face-off always runs), `undertoneVoteWeight` and `metalVoteWeight`. Add the season-specific axis weights, `fullEvidenceWeight`, the prior's `fillWeight`, `tieWindow` and `retire` rule, the face-off rules and the confidence terms.
3. **`Traits.temperature(of: .olive)`** returns +0.5 today. Olive must give no temperature. Remove the olive option from the warm-or-cool round.
4. **`SeasonEngine.sequence`** (`metals`, `undertone`, `depth`, `chroma`) becomes the adaptive order in 4.5; `SessionChoices` reads votes from the data instead of parsing families out of ids.
5. **`RoundBuilder.metals()`** adds copper or bronze from `richMetalsFrom` (deep skin). Remove: the same three metals for everyone. **`Metal.best(for:)`** uses `depthLevel` to choose gold or silver for neutral skin. Remove: the best metal comes from the season, plus her pick.
6. **`RoundBuilder.depth()`** predicts from contrast. Remove the prediction: the value rounds never have a guess.
7. **`RoundBuilder.undertone()`** (four reds including an olive) becomes `temp.poles` + `temp.strength` (+ `temp.tiebreak`).
8. **`RoundBuilder.faceOff`** (one round of four drapes that decides outright) becomes up to three pair rounds, best of three.
9. **`RoundBuilder.contrast()`** and `DrapeDimension.contrast`: the contrast round is not part of the season decision. Drop it from the session, or keep it after the reveal as a styling question.
10. **`PaletteConfiguration.lightnessSpread`** is keyed by the photo's raw contrast level, which gives deep-skinned people narrower palettes for the reason in 4.9. Use the season's own spread.
11. **`DrapeRound`**: add `allowsCantTell` and the cue line; allow two to five listed options; `DrapeOption.predictedFit` is for the after-pick line only, never for ordering. **`DrapeFamily`** needs the in-between steps (`bitLighter`, `bitDeeper`, `bitSofter`, `bitBrighter`) or options should carry their vote instead.
12. **`SeasonVerdict`**: keep the shape; `runnerUp` is the other face-off finalist; consider a `leans: [String]` field. `photoOnlyConfidenceCap` becomes 0.35.
13. **`DrapingPlan.rounds`** (a fixed preview of undertone, chroma, depth, contrast) no longer matches the session; drop it or rebuild it from the new rounds.
14. **App side** (`Nuanced/Draping`): `DrapingSequence` already shuffles each round's stack with a session seed, which is what 5.1 asks for; the opener must keep its order. It treats the metals as a stage after the rounds; under this spec the metals come second. `DrapingCopy.photoGuess` already shows the photo's guess last.

### 9.4 Invariants to carry into `swift test`

1. Twelve seasons, each once; exactly one axis at ±1; family signs hold.
2. Every colour is inside sRGB and its hex converts back to the same Lab.
3. `prior`, `rank`, `nextRound` and `verdict` take no depth argument; the same choices give the same verdict at every depth level.
4. The value prior is absent for every profile; contrast is never read.
5. With every axis answered and the face-off won, the verdict is the same for every profile.
6. Every season is the verdict for some choices, at every depth level.
7. The verdict is always one of the two finalists.
8. At most 33 flips: 5 + 3 + 7 + 5 + 5 + 2 + 6.
9. Confidence never exceeds 0.90, and never exceeds 0.35 without a choice.
10. Options shown together meet the ΔE minimums in 5.2 at every depth level; every drape is ΔE 12 clear of the measured skin.
11. A deep or very-deep lip or blush is never pale and low-chroma; every makeup colour meets its visibility minimum.
12. No name refers to two colours within a season; no banned word in any name.

## 10. Validation results

`python3 docs/design/validate_season_palettes.py` runs 86 checks; all pass. It re-implements the colour maths and the decision procedure independently of the generator.

**Colours and seasons**

| Check | Result |
|---|---|
| all twelve seasons present, once each, with the app's names | passes: 12 seasons |
| the two deepest seasons are named Deep Autumn and Deep Winter, with no other word for deep | passes |
| every season has id, name, family, dominant, secondary, tagline, description, colours, metals, makeup | passes |
| colour groups are neutrals (5), core (8), accents (3), skip (3) | passes |
| metals have best, alsoWorks and skip | passes |
| makeup has lips, blush, eyes and liner for fairLight, medium, deep and veryDeep | passes |
| ring lists all twelve and each season's neighbours are its ring neighbours | passes |
| sisters are mutual | passes |
| exactly one axis sits at +/-1 (the dominant trait) for every season | passes |
| family signs hold (spring warm-light-bright, summer cool-light-soft, autumn warm-deep-soft, winter cool-deep-bright) | passes |
| taglines are one line, unique and end with a full stop | passes |
| every colour has a #RRGGBB hex | passes: 1916 colours |
| every colour's Lab is its hex's Lab (D65), to rounding | passes: largest error 0.0050 |
| every colour is inside the sRGB gamut and its Lab converts back to the same hex | passes: 0 outside |
| every colour's LCh agrees with its Lab | passes: 0 disagree |
| every colour name is plain lower-case words with no banned word (dark, dull, muddy, nude, coffee and chocolate names, ...) | passes |
| core colours sit in their season's temperature range (every slot, and on average) | passes |
| core colours' mean L* sits in their season's value range | passes |
| core colours' mean C* sits in their season's chroma range | passes |
| the Light seasons have the highest mean L* (and at least 68) | passes: Light 73.7-74.0, highest other 63.1 |
| the Deep seasons have the lowest mean L* (and at most 44) | passes: Deep 34.4-37.0, lowest other 45.6 |
| the Soft seasons have the lowest mean C* | passes: Soft 25.4-25.4, lowest other 34.3 |
| the Bright seasons have the highest mean C* | passes: Bright 56.1-60.2, highest other 51.4 |
| the Warm and Cool seasons sit at the temperature poles (warmth of at least 0.86 either way), the other eight lean (0.25-0.75) | passes: poles 0.99-1.01, leaning 0.48-0.56 |
| Light seasons have no very deep neutral (deepest L* >= 38); Winters have white (>= 96) and black (<= 10) | passes |
| after the depth nudge at either extreme, every Light palette is still lighter than every Deep palette | passes: gap 24.7 L* |
| every ring neighbour and sister pair: mean same-slot CIEDE2000 >= 7, at least 5 of 8 slots >= 6, and a defining gap (mean L* >= 5, mean C* >= 6 or warmth >= 0.4) | passes: closest pair 7.1 (softAutumn / softSummer) |
| all 66 season pairs: mean same-slot CIEDE2000 >= 7 | passes: smallest 7.1 (softSummer / softAutumn) |
| every skip colour is >= 25 degrees of hue or >= 15 C* from every core colour of its season | passes |
| every skip colour is on the opposite temperature side, or >= 25 L* or >= 20 C* from the season's core mean | passes |
| every skip colour is >= 10 CIEDE2000 from every neutral, core and accent colour of its season | passes: smallest 11.6 |
| within a season, no two neutrals, core colours or accents are closer than 5 CIEDE2000 | passes: smallest 5.3 |
| temp.poles: options shown together are >= 10 CIEDE2000 apart | passes: smallest 22.8 |
| temp.strength: options shown together are >= 10 CIEDE2000 apart | passes: smallest 10.6 |
| temp.tiebreak: options shown together are >= 10 CIEDE2000 apart | passes: smallest 37.5 |
| value.triad: options shown together are >= 10 CIEDE2000 apart | passes: smallest 19.3 |
| value.refine: options shown together are >= 10 CIEDE2000 apart | passes: smallest 19.6 |
| olive: options shown together are >= 10 CIEDE2000 apart | passes: smallest 15.1 |
| metals: options shown together are >= 10 CIEDE2000 apart | passes: smallest 21.1 |
| opener suits: options shown together are >= 10 CIEDE2000 apart | passes: smallest 24.4 |
| chroma.triad: options are >= 7 CIEDE2000 and >= 14 C* apart | passes: smallest 7.6 dE00, 18.2 C* |
| chroma.refine: options are >= 7 CIEDE2000 and >= 14 C* apart | passes: smallest 7.1 dE00, 16.3 C* |
| the opener's clash is >= 15 CIEDE2000 from every suit it is shown with, and the two extremes >= 30 from each other | passes: smallest 17.8; extremes 46.8 |
| each comparison changes one property only (temperature: hue; value: L*; chroma: C*) | passes |
| value options are ordered lighter to deeper | passes |
| drape names are unique within every set shown together | passes |
| every drape is >= 12 CIEDE2000 from typical skin at its depth band | passes: smallest 12.3; against cooler, warmer, softer and richer skin 10.3 |
| every drape is >= 9 CIEDE2000 from cooler, warmer, softer and more saturated skin at its depth band | passes: smallest 10.3 |
| the lighter / middle / deeper ladder keeps >= 12 L* between steps and >= 7 L* from the skin at every skin L* 18-92 | passes: 75 depths |
| face-offs: all 66 season pairs have three matched pairs, each >= 10 CIEDE2000 apart | passes: smallest 10.2 |
| every option a round's branches name exists for every depth band, and every vote is an axis, a value in -1...1 and a positive weight | passes |
| every makeup colour is clear of the skin at its depth band (typical skin and four variants), by its role's minimum | passes: lips >= 8.0, blush >= 12.0 on deep; lips >= 8.6, blush >= 16.3 on very deep |
| deep and very-deep lips and blush are deep enough or saturated enough to show (L* <= skin + 2, or C* >= 40; the natural lip: L* <= skin + 8 and C* >= 22) | passes |
| no deep or very-deep lip or blush is a pale, low-chroma (chalky) colour | passes |
| deep and very-deep eye colours: no pale frost on the lid; definer and liner deeper than the skin | passes |
| across bands, lips and blush get deeper and blush more pigmented, and the hue stays the season's | passes |
| at every depth band the season still shows: Light lips lighter than Deep, Bright blush clearer than Soft, Warm lips warmer than Cool | passes |
| no duplicate names within a season: a name never refers to two different colours (wardrobe, metals and all makeup bands) | passes |
| best metal follows temperature (gold family when warm, silver family when cool); the four true seasons skip the other side; finish follows chroma | passes |

**Decision simulation** (verbatim from the validator)

```
== J1. Every answer pattern (no photo): who leads, who reaches the final two
PASS  every season leads after the axis rounds for some answer pattern  [15552 patterns; smallest share 2.7% (warmSpring)]
PASS  every season can be the verdict (it reaches a face-off it can win)
     15552 answer patterns; median margin between the top two 0.28; 46% of patterns have margin < 0.25 (why the face-off always runs)
     season          leads    in the final two
     Light Spring     11.4%    19.3%
     Warm Spring       2.7%    10.0%
     Bright Spring    10.9%    20.1%
     Light Summer     11.2%    19.4%
     Cool Summer       3.8%    11.3%
     Soft Summer      11.2%    21.5%
     Soft Autumn      11.1%    21.3%
     Warm Autumn       3.8%    11.1%
     Deep Autumn      10.9%    19.2%
     Deep Winter      10.4%    18.4%
     Cool Winter       2.7%     9.7%
     Bright Winter     9.8%    18.8%

== J2. Synthetic people: 137 true colourings x 10 depth levels x 8 photo readings
PASS  a person whose true colouring is a season's own is given that season, at every depth and whatever the photo said  [960 of 960 sessions]
PASS  every one of the twelve seasons is reached at every one of the ten depth levels  [veryFair 12, fair 12, light 12, lightMedium 12, medium 12, mediumDeep 12, deep 12, veryDeep 12, extraDeep 12, ultraDeep 12]
PASS  deep and very-deep skin (levels deep, very deep, extra deep, ultra deep) reach all twelve seasons  [deep 12/12, veryDeep 12/12, extraDeep 12/12, ultraDeep 12/12]
PASS  skin depth never changes the result: same colouring, same photo reading, ten depths, one season  [0 of 1096 colouring-and-reading combinations changed with depth]
PASS  choices outrank the prior: across eight photo readings the season changes only where her own answers left a tie for the photo to break  [90 of 1370 colouring-and-depth combinations changed with the photo reading, all 90 among the 260 where her answers tied two seasons; 0 changed without a tie]
     10960 sessions; flips 24-33 (mean 26.9); confidence 0.15-0.89 (mean 0.57)
     grid colourings (many sit between seasons): verdict is the nearest season in 93% of sessions, nearest or second-nearest in 100%

== J3. The photo against the choices
PASS  with a photo that reads the opposite temperature and chroma, her choices still give her season  [120 of 120; the photo alone would have been wrong in 120 of 120]
PASS  a photo-only estimate is capped at 0.35 confidence and marked as the photo's
PASS  with no stated undertone and no choices the confidence is at the floor (nothing is known)  [confidence 0.15]
PASS  the photo never reads light or deep: the value prior is absent for every profile
PASS  contrast and skin depth are not inputs: absent, low or high contrast and any depth give the same prior
PASS  olive: no temperature prior (olive is not treated as warm); a slight olive lean halves the temperature prior
PASS  undertone not stated: no prior on any axis
PASS  preferring the opener's clash retires the photo prior for the session

== J4. Contradictions and can't-tell
PASS  a face-off that goes 2-0 against the leader overturns it, at lower confidence  [deepWinter 0.89 -> coolWinter 0.40]
PASS  a 2-1 face-off for the leader keeps the leader, with less confidence than a clean win  [0.77 against 0.89]
PASS  can't tell on everything still names one season, at the confidence floor  [Cool Summer, confidence 0.15]
PASS  gold-or-silver against warm-or-cool triggers the second look
PASS  warm, then the cool-leaning green, triggers the second look
PASS  consistent temperature answers skip the second look
PASS  a colouring the twelve do not cover (cool, deep and soft) gets its nearest season with the unmatched trait reported as a lean  [Soft Summer, runner-up Deep Winter, lean on value, confidence 0.60]
PASS  the same photo and the same choices always give the same result

== J5. Unsteady eyes (seeded Monte Carlo)
     each pick wrong 10% of the time: right season 88% (by season 82%-92%); right or named runner-up 90%; mean confidence when right 0.77, when wrong 0.54
PASS  at 10% pick noise the right season is still the result at least 70% of the time, and is named (result or runner-up) 85%  [88%, 90%]
PASS  confidence is higher on average when the result is right than when it is wrong
     each pick wrong 20% of the time: right season 71% (by season 61%-78%); right or named runner-up 77%; mean confidence when right 0.71, when wrong 0.53

== J6. For comparison: fixed thresholds on the skin reading (the earlier app's approach)
     fixed thresholds send deep and very-deep skin (4 levels x 5 undertone variants) to 3 season(s): Deep Autumn 15, Warm Autumn 4, Warm Spring 1
     this design: the same depths reach 12 of 12, because depth is not an input to the decision
PASS  fixed thresholds confine deep skin to a few seasons; this design does not  [3 against 12]

== J7. Session length
     flips 24-33 (mean 26.9), picks 8-12 (mean 9.3); time 2:20-3:12 (median 2:35) at 3.0 s a flip and 6 s a pick
PASS  a session is at most 33 flips and under three and a half minutes at the assumed pace
```

Read these as checks on the logic: every season is reachable at every depth, depth and the photo cannot drag a decided result, and contradictions lower confidence instead of forcing an answer. They say nothing about whether real people see what the model assumes.

## 11. Open questions

For the owner:

1. **A close call still names one season.** Below 0.55 the app shows the runner-up's palette beside it. Is that acceptable, or should the result always be a single palette?
2. **"Can't tell" in every round.** It lengthens some sessions and lowers confidence, and it is where the photo is allowed to break a tie. Keep it?
3. **Session length.** About 2¼ to 3¼ minutes and 24 to 33 flips. Each axis is asked twice, in two colour families; cutting the refine rounds saves about 30 s and makes one mistaken tap much more costly.
4. **Metals second, or last?** Here the metals come right after the opener as a light first reading. Korean-style sessions test metals after the colours. The app's draping currently places them last.
5. **Should the metals round also test finish and depth** (antique gold, pewter)? It would add flips; today finish comes from the season.
6. **Help text and the word other systems use for the Deep seasons.** Many users will have seen it. This spec never shows it. Mention it once in help, or not at all?
7. **Redo.** Keep the latest result and show the history, never average: agreed?
8. **A second pair of eyes.** Would a "let a friend choose" mode be welcome? It may be more accurate than choosing for yourself.
9. **Logging**, with consent and without identity: season by depth level, the position of each pick in its stack, and how often "lighter" wins by depth. This is how a relapse into two seasons for deep skin would be noticed.
10. **Food and drink words.** Browns avoid coffee and chocolate names; fruit, flower and spice names (raspberry, peach, cinnamon) are kept for other colours. Is that the right line?

Needing real photos or real people:

11. Do on-screen picks match an in-person draping, at each depth? This decides whether the whole approach works.
12. Do people with deep skin pick "lighter" more often than people with light skin pick "deeper"? If so the personal ladder (follow 0.25, step 25) needs retuning.
13. Where should the season coordinates, the axis weights (1.4 / 1.0 / 0.7) and the vote values sit? They need people typed in person by analysts who work with deep skin.
14. Are Warm Autumn and Deep Autumn clients "soft" or "middle" on chroma in practice? Research says soft; one design argued otherwise from colour maths.
15. Does the opener's clash actually clash? It depends on ToneProfile's accuracy on deep skin, which is unknown.
16. Is rose gold a temperature bridge (weight 0.25 at T 0), or does its pink-or-copper lean matter?
17. Does the olive check separate anyone, and are the olive variant's hue shifts right?
18. Do the deep and very-deep makeup rungs show, in real products, on real skin? A makeup artist who works on deep skin should review 6.5, most of all the Light and Soft seasons.
19. Is the green ladder evenly spaced to the eye, and can people tell 28% from 60% chroma on a phone?
20. Should the photo be white-balanced from the eye whites before draping, and should the scan refuse a strong cast?
21. Would Display P3 drapes help the Bright seasons enough to be worth it?
22. Do people who cannot tell the warm and cool drapes apart (colour-vision differences) need another path?
