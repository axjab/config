# HUD spec: Claude Code status line

| | |
|---|---|
| Spec version | 1.0 (2026-12-13) |
| Reference implementation | `~/.claude/statusline.sh` (bash 5.2, jq 1.7). It implements the defaults only; see §11 for where it differs |
| Target width | ~36–40 columns. Line 2 is the widest line |

This document is the source of truth. An implementation that follows it, starting from the configuration in §1, reproduces the HUD. Each section is normative unless it is marked *informative*.

---

## 1. Configuration

Every option is listed here with its default. With these defaults you get the HUD in §2.

**How values are resolved.** The block below goes at the top of the implementation. If the process environment has a variable with the same name, that value is used instead. The status line command inherits Claude Code's environment, so you can export a variable in your shell profile to override an option. An invalid value falls back to its default.

**Types.** `bool` is `0` or `1`. `int` is a base-10 integer. `hue` is an xterm-256 color index from 0 to 255. `enum` must be one of the values listed.

```bash
# ════════════════════════════ HUD CONFIG ════════════════════════════

# ── Lines: which lines are drawn, and in what order ───────────────────
HUD_LINES="path model sess week cash"   # space-separated tokens; leave one out to hide that line
                                        # tokens: path model sess week cash

# ── Path line ─────────────────────────────────────────────────────────
HUD_PATH_TILDE=1        # bool  show $HOME as ~
HUD_PATH_MAX=30         # int   paths longer than this are shortened to first/…/last-two (§7.6)
HUD_SHOW_GIT=1          # bool  show " │ ⎇ <branch>" (the short SHA on a detached HEAD)
HUD_SHOW_DIRTY=1        # bool  show a yellow * after the branch when tracked files have changes

# ── Model line ────────────────────────────────────────────────────────
HUD_SHOW_CTX=1          # bool  show the context-window meter
HUD_SHOW_COST=1         # bool  show the session cost in $
HUD_SHOW_DURATION=1     # bool  show session wall time in minutes

# ── Bars ──────────────────────────────────────────────────────────────
HUD_SHOW_BAR=1          # bool  draw the bars (0 leaves only numbers)
HUD_BAR_MODE=drain      # enum  drain: full at 0% used, empties like an HP bar
                        #       fill:  empty at 0% used, fills up as usage grows
HUD_BAR_WIDTH=10        # int   cells in the sess, week and cash bars
HUD_BAR_WIDTH_CTX=6     # int   cells in the ctx bar
HUD_GLYPH_FULL="█"      # str   filled cell (U+2588)
HUD_GLYPH_EMPTY="░"     # str   empty cell  (U+2591)

# ── Values beside the bars ────────────────────────────────────────────
HUD_SHOW_PCT=1          # bool  show the percentage after every bar
HUD_SHOW_PCT_CTX=       # bool  per-meter overrides; leave empty to use HUD_SHOW_PCT
HUD_SHOW_PCT_SESS=
HUD_SHOW_PCT_WEEK=
HUD_SHOW_PCT_CASH=
HUD_PCT_MODE=left       # enum  left: show 100 − used | used: show used
HUD_SHOW_RESET=1        # bool  show the "↻<countdown>" to reset on sess and week
HUD_SHOW_CASH_USD=1     # bool  show the "$<remaining>" on the cash line

# ── Labels ────────────────────────────────────────────────────────────
HUD_LABEL_CTX=ctx
HUD_LABEL_SESS=sess
HUD_LABEL_WEEK=week
HUD_LABEL_CASH=cash

# ── Color ─────────────────────────────────────────────────────────────
HUD_COLOR=1             # bool  0 emits no ANSI escapes. Setting NO_COLOR (any value) also forces 0
HUD_PCT_COLOR=severity  # enum  severity: green/yellow/red by usage (§7.4)
                        #       bar:      same hue as the meter's bar
                        #       plain:    no color
HUD_WARN_AT=50          # int   used% at which severity turns yellow
HUD_CRIT_AT=80          # int   used% at which severity turns red
HUD_HUE_CTX=80          # hue   teal
HUD_HUE_SESS=114        # hue   soft green
HUD_HUE_WEEK=75         # hue   sky blue
HUD_HUE_CASH=176        # hue   orchid

# ════════════════════════════════════════════════════════════════════
```

**How the switches interact:**

- The `ctx` meter is a segment of the model line, not a line of its own. `HUD_SHOW_CTX` controls it.
- A meter shows its bar only if `HUD_SHOW_BAR=1`. It shows its percentage only if its effective `HUD_SHOW_PCT_*` is 1.
- A meter that shows neither a bar, a percentage nor any trailing value is left out entirely. For a limit line, the trailing value is the reset; for the cash line, it is the dollar amount.
- A line that has no data (§9) is left out, even if its token is in `HUD_LINES`.
- `HUD_BAR_MODE` and `HUD_PCT_MODE` are independent. The consistent pairs are `drain`+`left` (the default) and `fill`+`used`.

---

## 2. Rendered output (*informative*)

With the defaults, at 6% context used and 8% of both limits used, inside a git repo with uncommitted changes:

```
~/agent-architect │ ⎇ master*
Opus 5.5 │ ctx ██████ 94% │ $0.43 19m
sess █████████░  92% ↻1h22m
week █████████░  92% ↻5d14h
```

Each part of that output:

```
~/agent-architect │ ⎇ master*            path (bold blue) · sep (dim) · branch (magenta) · dirty (yellow)
Opus 5.5 │ ctx ██████ 94% │ $0.43 19m    model (cyan) · ctx meter · cost and duration (dim)
sess █████████░  92% ↻1h22m              label · bar (hue 114) · pct padded to 3 · reset (dim)
week █████████░  92% ↻5d14h              label · bar (hue 75)  · pct padded to 3 · reset (dim)
cash ███████░░░  70% $70                 only when the account has a spend limit (hue 176)
```

---

## 3. Runtime contract

| Aspect | Requirement |
|---|---|
| Invocation | Claude Code runs the configured command on each status update, and also every `refreshInterval` seconds |
| Input | One JSON object on stdin (§5). The input may be malformed or empty; every field is optional |
| Output | Lines on stdout, each ending in `\n`, with no trailing spaces. Escapes must not be left open: every styled run ends with `\e[0m` |
| Exit status | Always `0`. Anything written to stderr is ignored, but the script must not depend on it |
| Failure mode | Never fail the whole HUD because of one field. A missing or invalid field removes only its own segment |
| Side effects | None. Git calls use `--no-optional-locks` so that a refresh never takes `index.lock` while the user is running git |
| Locale | Format numbers with `LC_NUMERIC=C` behaviour (`.` as the decimal separator) |
| Cost | The script runs often, so it must stay cheap. Calling `jq` once per field is fine; a single `jq` pass is better |

---

## 4. Installation and dependencies

Put this in `~/.claude/settings.json`:

```json
"statusLine": {
  "type": "command",
  "command": "~/.claude/statusline.sh",
  "padding": 0,
  "refreshInterval": 30
}
```

The script must be executable: run `chmod +x ~/.claude/statusline.sh`. It has a `#!/usr/bin/env bash` shebang.

| Dependency | Used for |
|---|---|
| bash ≥ 4 | Arrays, `$'…'` escapes, `(( ))` |
| jq | Reading the input JSON |
| git | Branch and dirty state. Optional: without it, the git segment is left out |
| date (`+%s`) | The current epoch for countdowns |
| awk | Dollar arithmetic with decimals |
| Terminal | UTF-8, xterm-256 color, and a font that has every glyph in §8.2 |

---

## 5. Input fields

These are the fields this HUD reads. Field names follow Claude Code's status line JSON as observed on 2026-12-13; check them again after a Claude Code upgrade.

| JSON path | Type | Used for | If absent |
|---|---|---|---|
| `.workspace.current_dir` | string | Path line and git lookups | Fall back to `$PWD` |
| `.model.display_name` | string | Model name | Show `?` |
| `.context_window.used_percentage` | number 0–100 | ctx meter | Leave out the ctx segment |
| `.cost.total_cost_usd` | number | Cost | Leave out the cost |
| `.cost.total_duration_ms` | number | Duration | Leave out the duration |
| `.rate_limits.five_hour.used_percentage` | number 0–100 | sess meter | Leave out the sess line |
| `.rate_limits.five_hour.resets_at` | epoch seconds | sess countdown | Leave out the `↻` field |
| `.rate_limits.seven_day.used_percentage` | number 0–100 | week meter | Leave out the week line |
| `.rate_limits.seven_day.resets_at` | epoch seconds | week countdown | Leave out the `↻` field |
| `.rate_limits.spend_limit.used_percentage` | number 0–100 | cash meter | Leave out the cash line |
| `.rate_limits.spend_limit.used_usd` | number | Cash remaining | Treat as `0` |
| `.rate_limits.spend_limit.limit_usd` | number | Cash remaining | Leave out the `$` field |

A JSON `null` counts as absent. `spend_limit` has not been observed on this account; the cash line is drawn only when it is present.

---

## 6. Lines

The grammar below uses these conventions. `[ ]` marks an optional part, which is present only when its toggle is on and its data exists. `SEP` is ` │ `: a space, then a dim `│`, then a space. The styles are listed in §8.

### 6.1 `path`

```
path  := PATH [ SEP BRANCH [ DIRTY ] ]
PATH  := shorten(tilde(cwd))                          bold + blue     (§7.6)
BRANCH:= "⎇ " name                                     magenta
DIRTY := "*"                                           yellow, directly after the name
```

- `name` is the output of `git -C <cwd> --no-optional-locks symbolic-ref --short -q HEAD`. If that fails, use `git … rev-parse --short HEAD` (detached HEAD). If both fail, the directory is not a repo, so leave out the whole branch part.
- DIRTY is shown when `git -C <cwd> --no-optional-locks status --porcelain -uno` prints at least one line. Staged and unstaged changes to tracked files count. Untracked files do not.

### 6.2 `model`

```
model     := MODEL [ SEP CTX ] [ SEP MONEYTIME ]
MODEL     := display_name | "?"                       cyan
CTX       := label [ " " BAR(w=HUD_BAR_WIDTH_CTX) ] [ " " PCT(pad=0) "%" ]
MONEYTIME := [ "$" cost ] [ " " ] [ minutes "m" ]     dim. The single space appears only when both are present
cost      := total_cost_usd formatted %.2f
minutes   := floor(total_duration_ms / 60000), never converted to hours (121m stays 121m)
```

### 6.3 `sess` and `week`

```
limit := label [ " " BAR(w=HUD_BAR_WIDTH) ] [ " " PCT(pad=3) "%" ] [ " ↻" COUNTDOWN ]
```

- `↻` and the countdown are dim. Because `PCT` is padded to 3, the percent signs line up across lines.
- `sess` reads from `five_hour` and `week` reads from `seven_day`.

### 6.4 `cash`

```
cash := label [ " " BAR(w=HUD_BAR_WIDTH) ] [ " " PCT(pad=3) "%" ] [ " $" remaining ]
remaining := round(limit_usd − used_usd), clamped at ≥ 0, with no decimals       dim
```

There is no separate "weekly budget left" line, because the `week` meter already shows that.

---

## 7. Algorithms

### 7.1 Normalise

```
u = clamp(trunc(used_percentage), 0, 100)     # trunc: drop the fraction. 87.6 → 87, 49.9 → 49
```

Every later step uses `u` (an integer), never the raw value.

### 7.2 Bar

```
k      = floor((u * W + 50) / 100)            # cells' worth of usage, rounded half up
filled = (HUD_BAR_MODE == drain) ? W − k : k
bar    = HUD_GLYPH_FULL × filled  +  HUD_GLYPH_EMPTY × (W − filled)
```

The whole bar is drawn in its meter's hue, empty cells included: `\e[38;5;<hue>m … \e[0m`.

Some worked values:

| u | W | k | drain bar |
|---|---|---|---|
| 6 | 6 | 0 | `██████` |
| 87 | 6 | 5 | `█░░░░░` |
| 8 | 10 | 1 | `█████████░` |
| 49 | 10 | 5 | `█████░░░░░` |
| 79 | 10 | 8 | `██░░░░░░░░` |
| 100 | 10 | 10 | `░░░░░░░░░░` |

### 7.3 Percentage

```
value = (HUD_PCT_MODE == left) ? 100 − u : u
PCT   = value, right-aligned to the line's pad width (3 for limit and cash lines, 0 for ctx)
```

### 7.4 Severity color

Severity always depends on **used** (`u`), whatever `HUD_PCT_MODE` is set to.

| Condition | Color | SGR |
|---|---|---|
| `u < HUD_WARN_AT` | green | `32` |
| `HUD_WARN_AT ≤ u < HUD_CRIT_AT` | yellow | `33` |
| `u ≥ HUD_CRIT_AT` | red | `31` |

When `HUD_PCT_COLOR=severity`, the color covers the number and its `%`.

### 7.5 Countdown

```
d = max(0, resets_at − now)                   # whole seconds; each unit below is floored
d ≥ 86400  →  "<D>d<H>h"        e.g. 5d14h, 1d1h       (H is not padded)
d ≥ 3600   →  "<H>h<MM>m"       e.g. 1h22m, 2h05m      (MM is zero-padded to 2)
otherwise  →  "<M>m"            e.g. 20m, 0m
```

### 7.6 Path

1. **Tilde.** If `HUD_PATH_TILDE=1` and `cwd` equals `$HOME` or starts with `$HOME/`, replace that prefix with `~`.
2. **Shorten.** If the length is greater than `HUD_PATH_MAX` characters (code points, not bytes), split on `/`. If there are more than 3 segments, output `seg[0]/…/seg[n−2]/seg[n−1]`. An absolute path has an empty `seg[0]`, so it becomes `/…/a/b`. Otherwise leave the path as it is.

| Input (HOME=/home/agent) | Output |
|---|---|
| `/home/agent/agent-architect` | `~/agent-architect` |
| `/home/agent/projects/clients/acme/web-frontend` | `~/…/acme/web-frontend` |
| `/var/lib/very/long/directory/name/here` | `/…/name/here` |

---

## 8. Styling

### 8.1 Palette

| Element | SGR | Notes |
|---|---|---|
| Reset | `0` | Closes every styled run |
| Path | `34` + `1` | Blue, bold |
| Separator `│` | `2` | Dim |
| Branch `⎇ name` | `35` | Magenta |
| Dirty `*` | `33` | Yellow |
| Model | `36` | Cyan |
| Cost, duration, `↻` countdown, `$` remaining | `2` | Dim |
| Labels (`ctx`, `sess` …) | none | Terminal default |
| ctx bar | `38;5;80` | `HUD_HUE_CTX` |
| sess bar | `38;5;114` | `HUD_HUE_SESS` |
| week bar | `38;5;75` | `HUD_HUE_WEEK` |
| cash bar | `38;5;176` | `HUD_HUE_CASH` |
| Percent | `32` / `33` / `31` | §7.4, under `HUD_PCT_COLOR=severity` |

### 8.2 Glyphs

| Glyph | Code point | Role |
|---|---|---|
| `│` | U+2502 | Segment separator |
| `⎇` | U+2387 | Branch marker |
| `█` | U+2588 | Filled bar cell |
| `░` | U+2591 | Empty bar cell |
| `↻` | U+21BB | Reset countdown marker |
| `…` | U+2026 | Path elision |

---

## 9. Edge cases

| Situation | Result |
|---|---|
| Malformed or empty stdin | Path line comes from `$PWD`, model line is `?`, nothing else is drawn |
| `used_percentage` < 0 or > 100 | Clamped by §7.1. The bar and the number both stay within 0–100 |
| Decimal `used_percentage` | Truncated (§7.1) |
| `resets_at` in the past | Countdown shows `0m` |
| `resets_at` absent | The `↻` field is left out entirely, including the glyph |
| Only one of cost or duration | That one is shown alone after `SEP` |
| `cwd` is not a git repo, or git is missing | No branch segment |
| Detached HEAD | Short SHA in place of the branch name |
| `limit_usd` < `used_usd` | `$0` |
| `HUD_COLOR=0` or `NO_COLOR` set | Same text with no escape sequences |

---

## 10. Test vectors

These were produced by the reference implementation on 2026-12-13, with ANSI stripped. Setup: `HOME=/home/agent`, and each `current_dir` is not inside a git repo. `now+N` means the current epoch plus N seconds. The N values are chosen so that a few seconds of drift does not change the output.

**T1: baseline**
```json
{"model":{"display_name":"Opus 5.5"},"workspace":{"current_dir":"/srv/demo"},
 "context_window":{"used_percentage":6},"cost":{"total_cost_usd":0.43,"total_duration_ms":1140000},
 "rate_limits":{"five_hour":{"used_percentage":8,"resets_at":now+4950},
                "seven_day":{"used_percentage":8,"resets_at":now+484200}}}
```
```
/srv/demo
Opus 5.5 │ ctx ██████ 94% │ $0.43 19m
sess █████████░  92% ↻1h22m
week █████████░  92% ↻5d14h
```
Line 2 with escapes:
`\e[36mOpus 5.5\e[0m \e[2m│\e[0m ctx \e[38;5;80m██████\e[0m \e[32m94%\e[0m \e[2m│\e[0m \e[2m$0.43\e[0m \e[2m19m\e[0m`

**T2: high usage, long path, reset in the past**
```json
{"model":{"display_name":"Sonnet 5.5"},"workspace":{"current_dir":"/home/agent/projects/clients/acme/web-frontend"},
 "context_window":{"used_percentage":87.6},"cost":{"total_cost_usd":12.5,"total_duration_ms":7260000},
 "rate_limits":{"five_hour":{"used_percentage":55,"resets_at":now+1230},
                "seven_day":{"used_percentage":100,"resets_at":now-60}}}
```
```
~/…/acme/web-frontend
Sonnet 5.5 │ ctx █░░░░░ 13% │ $12.50 121m
sess ████░░░░░░  45% ↻20m
week ░░░░░░░░░░   0% ↻0m
```
Colors: ctx 13% is red, sess 45% is yellow, week 0% is red.

**T3: no rate limits, no cost**
```json
{"model":{"display_name":"Haiku 5.5"},"workspace":{"current_dir":"/srv/demo"},"context_window":{"used_percentage":0}}
```
```
/srv/demo
Haiku 5.5 │ ctx ██████ 100%
```

**T4: thresholds, absolute-path elision, spend limit**
```json
{"model":{"display_name":"Opus 5.5"},"workspace":{"current_dir":"/var/lib/very/long/directory/name/here"},
 "context_window":{"used_percentage":50},"cost":{"total_cost_usd":3},
 "rate_limits":{"five_hour":{"used_percentage":49.9,"resets_at":now+59},
                "seven_day":{"used_percentage":79.99,"resets_at":now+91800},
                "spend_limit":{"used_percentage":30,"used_usd":30,"limit_usd":100}}}
```
```
/…/name/here
Opus 5.5 │ ctx ███░░░ 50% │ $3.00
sess █████░░░░░  51% ↻0m
week ██░░░░░░░░  21% ↻1d1h
cash ███████░░░  70% $70
```
Colors: ctx is yellow (u=50), sess is green (u=49), week is yellow (u=79), cash is green.

**T5: malformed input.** Input is `not json`. Output: line 1 is shortened `$PWD`, line 2 is `?`, and there is nothing else.

**T6: clamping and missing fields (spec behaviour; the reference fails this, see §11)**
```json
{"model":{"display_name":"X"},"workspace":{"current_dir":"/srv"},
 "context_window":{"used_percentage":-5},"cost":{"total_duration_ms":60000},
 "rate_limits":{"five_hour":{"used_percentage":10}}}
```
```
/srv
X │ ctx ██████ 100% │ 1m
sess █████████░  90%
```

**Toggle vectors.** Same input as T1, with the overrides shown:

| Override | Line 3 becomes |
|---|---|
| `HUD_SHOW_PCT=0` | `sess █████████░ ↻1h22m` |
| `HUD_SHOW_RESET=0` | `sess █████████░  92%` |
| `HUD_BAR_MODE=fill HUD_PCT_MODE=used` | `sess █░░░░░░░░░   8% ↻1h22m` |
| `HUD_SHOW_BAR=0` | `sess  92% ↻1h22m` |
| `HUD_LINES="path model"` | (lines 3–4 are not drawn) |

---

## 11. Where the reference implementation differs

`~/.claude/statusline.sh` as of 2026-12-13:

| # | Spec | Reference does |
|---|---|---|
| 1 | All of §1 is configurable | Defaults are hard-coded. None of the `HUD_*` options are read |
| 2 | Clamp `u` to 0–100 before computing the percentage (§7.1) | The percentage clamps only the top end, so −5 renders as `105%`. The bar is clamped correctly |
| 3 | Leave out `↻` when `resets_at` is absent | Prints a bare `↻` |
| 4 | Duration-only output still gets `SEP` | Joins with a plain space: `ctx ██████ 105% 1m` |
| 5 | Tilde only for `$HOME` or `$HOME/…` | Plain prefix match, so `/home/agentx` renders as `~x` |
| 6 | Cash remaining clamped at ≥ 0, percentage clamped | Neither is clamped |
| 7 | `LC_NUMERIC=C` | Inherits the locale, so `printf %.2f` may print `0,43` |
| 8 | `NO_COLOR` / `HUD_COLOR=0` | Always emits escapes |

---

## 12. History (*informative*)

| Date | Change |
|---|---|
| 2026-12-13 | Bars changed from fill to drain (HP style), and percentages now show what is left |
| 2026-12-13 | Each bar has its own hue; severity color moved to the percentage only |
| 2026-12-13 | Removed the `left N% of weekly budget` line because it repeated `week`. The spend-limit line was renamed `left` → `cash` and its percentage padded to 3 |
