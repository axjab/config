#!/usr/bin/env bash
# Portable HUD renderer (spec: ~/.claude/statusline.spec.md). Reads hud-state v1 or Claude Code status line JSON.
# No `set -e`: the HUD must always print and exit 0 (spec §7), so a bad field
# drops only its own segment instead of blanking the whole status line.
set -uo pipefail
export LC_NUMERIC=C # "0.43", never "0,43"

declare -A OPT_DEFAULT=() OPT_TYPE=()

# option NAME DEFAULT TYPE: an environment variable of the same name wins over DEFAULT.
option() {
    OPT_DEFAULT[$1]=$2
    OPT_TYPE[$1]=$3
    printf -v "$1" '%s' "${!1-$2}"
}

# ═══════════════════════════════ HUD CONFIG ═══════════════════════════════
# Lines, in order. Tokens: path model ctx sess week cash
option HUD_LINES          "path model ctx sess week"  lines
option HUD_LAYOUT         stack         'stack|inline'  # inline: one row joined by │ (tmux, titles)
# Path line
option HUD_PATH_TILDE     1             bool    # show $HOME as ~
option HUD_PATH_MAX       30            int     # longer paths become first/…/last-two
option HUD_SHOW_GIT       1             bool    # │ ⎇ branch (short SHA when detached)
option HUD_SHOW_DIRTY     1             bool    # yellow * when tracked files changed
option HUD_SHOW_PR        1             bool    # │ #42 ✓  PR of the current branch
# Model line
option HUD_SHOW_CTX       1             bool    # context-window meter
option HUD_SHOW_TOKENS    1             bool    # 84k/200k tokens in context, after the ctx meter
option HUD_SHOW_COST      1             bool    # $ API-list-price estimate
option HUD_SHOW_DURATION  1             bool    # session wall time, minutes
# Bars
option HUD_SHOW_BAR       1             bool
option HUD_BAR_MODE       drain         'drain|fill'  # drain: HP bar, full at 0% used
option HUD_BAR_WIDTH      10            int     # sess, week, cash
option HUD_BAR_WIDTH_CTX  10            int
option HUD_GLYPH_FULL     █             text
option HUD_GLYPH_EMPTY    ░             text
# Values beside the bars
option HUD_SHOW_PCT       0             bool    # percentage after every bar
option HUD_SHOW_PCT_CTX   ''            inherit # per-meter override; empty = HUD_SHOW_PCT
option HUD_SHOW_PCT_SESS  ''            inherit
option HUD_SHOW_PCT_WEEK  ''            inherit
option HUD_SHOW_PCT_CASH  ''            inherit
option HUD_PCT_MODE       left          'left|used'
option HUD_SHOW_RESET     1             bool    # ↻ countdown on sess and week
option HUD_SHOW_CASH_USD  1             bool    # $ remaining on the cash line
# Labels
option HUD_LABEL_CTX      ctx           text
option HUD_LABEL_SESS     sess          text
option HUD_LABEL_WEEK     week          text
option HUD_LABEL_CASH     cash          text
# Color (NO_COLOR, when set, forces HUD_COLOR=0)
option HUD_COLOR          1             bool
option HUD_PCT_COLOR      severity      'severity|bar|plain'
option HUD_WARN_AT        50            int     # used% → yellow
option HUD_CRIT_AT        80            int     # used% → red
option HUD_HUE_CTX        214           hue     # amber
option HUD_HUE_SESS       209           hue     # coral
option HUD_HUE_WEEK       221           hue     # gold
option HUD_HUE_CASH       180           hue     # tan
# ══════════════════════════════════════════════════════════════════════════

main() {
    validate_options
    read_input
    prepare_styles
    print_hud
    exit 0
}

validate_options() {
    local name
    for name in "${!OPT_TYPE[@]}"; do
        normalize_boolean "$name"
        if ! option_is_valid "${OPT_TYPE[$name]}" "${!name}"; then
            printf -v "$name" '%s' "${OPT_DEFAULT[$name]}"
        fi
    done
}

# The spec's config is TOML (true/false); environment overrides may use either spelling.
normalize_boolean() {
    if [[ ${OPT_TYPE[$1]} != @(bool|inherit) ]]; then
        return
    fi
    case ${!1} in
        true) printf -v "$1" 1 ;;
        false) printf -v "$1" 0 ;;
    esac
}

option_is_valid() {
    local type=$1 value=$2 word
    local -a words
    case $type in
        bool) [[ $value == [01] ]] ;;
        inherit) [[ -z $value || $value == [01] ]] ;;
        int) [[ $value =~ ^[0-9]{1,4}$ ]] ;;
        hue) [[ $value =~ ^[0-9]{1,3}$ ]] && ((10#$value <= 255)) ;;
        text) [[ -n $value ]] ;;
        lines)
            read -ra words <<<"$value"
            for word in "${words[@]}"; do
                if [[ $word != @(path|model|ctx|sess|week|cash) ]]; then
                    return 1
                fi
            done
            ;;
        *) [[ $value == @($type) ]] ;; # enum written as 'a|b'
    esac
}

read_input() {
    local json fields
    json=$(cat)
    # Input is either hud-state v1 (spec §3, marked "hud": 1) or Claude Code's
    # status line JSON (spec §6.1). One jq pass; \x1f keeps empty fields in
    # place, which a tab would collapse.
    fields=$(jq -r '
        def hud_state: [
            .context.tokens, .context.size,
            .cwd, .model, .context.used_pct, .cost_usd, .duration_ms,
            .limits.sess.used_pct, .limits.sess.resets_at,
            .limits.week.used_pct, .limits.week.resets_at,
            .limits.cash.used_pct, .limits.cash.remaining_usd,
            .pr.number, .pr.state, .pr.kind ];
        def claude_code: [
            # total_input_tokens reads 0 before the first reply; current_usage is null then.
            (.context_window | if .current_usage == null then null else .total_input_tokens end),
            .context_window.context_window_size,
            .workspace.current_dir, .model.display_name, .context_window.used_percentage,
            .cost.total_cost_usd, .cost.total_duration_ms,
            .rate_limits.five_hour.used_percentage, .rate_limits.five_hour.resets_at,
            .rate_limits.seven_day.used_percentage, .rate_limits.seven_day.resets_at,
            .rate_limits.spend_limit.used_percentage,
            (.rate_limits.spend_limit
                | if .limit_usd == null then null else .limit_usd - (.used_usd // 0) end),
            .pr.number, .pr.review_state, .pr.kind ];
        (if .hud == 1 then hud_state else claude_code end)
        | map(if . == null then "" else tostring end) | join("\u001f")' <<<"$json" 2>/dev/null)
    IFS=$'\x1f' read -r IN_TOK IN_TOK_SIZE IN_CWD IN_MODEL IN_CTX IN_COST IN_DUR IN_S5 IN_R5 IN_S7 IN_R7 \
        IN_SL IN_SL_LEFT IN_PR_NUM IN_PR_STATE IN_PR_KIND <<<"$fields"
}

prepare_styles() {
    COLOR_ON=$HUD_COLOR
    if [[ -n ${NO_COLOR+set} ]]; then
        COLOR_ON=0
    fi
    SEP=" $(paint 2 │) "
    # Stacked meter lines align their bars: pad every label to the longest one.
    LABEL_W=0
    if [[ $HUD_LAYOUT == stack ]]; then
        local l
        for l in "$HUD_LABEL_CTX" "$HUD_LABEL_SESS" "$HUD_LABEL_WEEK" "$HUD_LABEL_CASH"; do
            if ((${#l} > LABEL_W)); then
                LABEL_W=${#l}
            fi
        done
    fi
}

# label TEXT → TEXT right-padded to LABEL_W (no padding in the inline layout).
label() {
    printf '%-*s' "$LABEL_W" "$1"
}

# paint SGR TEXT
paint() {
    if [[ $COLOR_ON == 1 && -n $1 ]]; then
        printf '\e[%sm%s\e[0m' "$1" "$2"
    else
        printf '%s' "$2"
    fi
}

print_hud() {
    local token line joined=''
    local -a tokens
    read -ra tokens <<<"$HUD_LINES"
    for token in "${tokens[@]}"; do
        line=$("render_$token")
        if [[ -z $line ]]; then
            continue
        fi
        if [[ $HUD_LAYOUT == stack ]]; then
            printf '%s\n' "$line"
        else
            joined+=${joined:+$SEP}$line
        fi
    done
    if [[ -n $joined ]]; then
        printf '%s\n' "$joined"
    fi
}

# ── path line ──────────────────────────────────────────────────────────────
render_path() {
    local cwd=${IN_CWD:-$PWD}
    paint '1;38;5;208' "$(display_path "$cwd")"
    git_segment "$cwd"
    pr_segment
}

display_path() {
    local p=$1 home=${HOME:-} n
    local -a seg
    if [[ $HUD_PATH_TILDE == 1 && -n $home && ($p == "$home" || $p == "$home"/*) ]]; then
        p=\~${p#"$home"}
    fi
    if ((${#p} > HUD_PATH_MAX)); then
        IFS=/ read -ra seg <<<"$p"
        n=${#seg[@]}
        if ((n > 3)); then
            p="${seg[0]}/…/${seg[n - 2]}/${seg[n - 1]}"
        fi
    fi
    printf '%s' "$p"
}

git_segment() {
    local cwd=$1 branch
    if [[ $HUD_SHOW_GIT != 1 ]] || ! branch=$(git_branch "$cwd"); then
        return
    fi
    printf '%s%s' "$SEP" "$(paint "38;5;211" "⎇ $branch")"
    if [[ $HUD_SHOW_DIRTY == 1 ]] && worktree_is_dirty "$cwd"; then
        paint 33 '*'
    fi
}

git_branch() {
    # --no-optional-locks: a refresh must never take index.lock from the user's git.
    git -C "$1" --no-optional-locks symbolic-ref --short -q HEAD 2>/dev/null ||
        git -C "$1" --no-optional-locks rev-parse --short HEAD 2>/dev/null
}

worktree_is_dirty() {
    local change
    change=$(git -C "$1" --no-optional-locks status --porcelain -uno 2>/dev/null | head -n 1)
    [[ -n $change ]]
}

pr_segment() {
    local prefix='#'
    if [[ $HUD_SHOW_PR != 1 || ! $IN_PR_NUM =~ ^[0-9]+$ ]]; then
        return
    fi
    if [[ $IN_PR_KIND == mr ]]; then
        prefix='!' # GitLab merge request
    fi
    printf '%s%s' "$SEP" "$(paint "38;5;211" "$prefix$IN_PR_NUM")"
    case $IN_PR_STATE in
        approved) printf ' %s' "$(paint 32 ✓)" ;;
        changes_requested) printf ' %s' "$(paint 31 ✗)" ;;
        pending) printf ' %s' "$(paint 33 ●)" ;;
        draft) printf ' %s' "$(paint 2 ◌)" ;;
    esac
}

# ── model line ─────────────────────────────────────────────────────────────
render_model() {
    local money
    paint "38;5;216" "${IN_MODEL:-?}"
    money=$(money_time)
    if [[ -n $money ]]; then
        printf '%s%s' "$SEP" "$money"
    fi
}

# ── ctx line ───────────────────────────────────────────────────────────────
render_ctx() {
    local body=''
    if [[ $HUD_SHOW_CTX == 1 ]]; then
        body=$(meter_body "$IN_CTX" "$HUD_BAR_WIDTH_CTX" "$HUD_HUE_CTX" "$(pct_shown CTX)" 0)
    fi
    body+=$(tokens_text)
    if [[ -n $body ]]; then
        printf '%s%s' "$(label "$HUD_LABEL_CTX")" "$body"
    fi
}

# " 84k/200k", or " 84k" when the window size is unknown; empty when tokens are unknown.
tokens_text() {
    local text
    if [[ $HUD_SHOW_TOKENS != 1 || ! $IN_TOK =~ ^[0-9]+$ ]]; then
        return
    fi
    text=$(compact_count "$IN_TOK")
    if [[ $IN_TOK_SIZE =~ ^[0-9]+$ ]] && ((IN_TOK_SIZE > 0)); then
        text+=/$(compact_count "$IN_TOK_SIZE")
    fi
    printf ' %s' "$(paint 2 "$text")"
}

# 950 → 950, 84213 → 84k, 1000000 → 1M, 1250000 → 1.2M (always floored).
compact_count() {
    local n=$((10#$1)) tenths
    if ((n < 1000)); then
        printf '%d' "$n"
    elif ((n < 1000000)); then
        printf '%dk' $((n / 1000))
    else
        tenths=$((n / 100000 % 10))
        if ((tenths == 0)); then
            printf '%dM' $((n / 1000000))
        else
            printf '%d.%dM' $((n / 1000000)) "$tenths"
        fi
    fi
}

money_time() {
    local -a parts=()
    if [[ $HUD_SHOW_COST == 1 && $IN_COST =~ ^[0-9.eE+-]+$ ]]; then
        parts+=("$(paint 2 "\$$(printf '%.2f' "$IN_COST")")")
    fi
    if [[ $HUD_SHOW_DURATION == 1 && $IN_DUR =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
        parts+=("$(paint 2 "$((${IN_DUR%.*} / 60000))m")")
    fi
    printf '%s' "${parts[*]}"
}

# ── meters ─────────────────────────────────────────────────────────────────
# meter_body RAW_USED WIDTH HUE SHOW_PCT PAD → "[ bar][ pct%]"; fails when RAW_USED is unusable.
meter_body() {
    local u
    if ! u=$(normalize_pct "$1"); then
        return 1
    fi
    if [[ $HUD_SHOW_BAR == 1 ]]; then
        printf ' %s' "$(bar "$u" "$2" "$3")"
    fi
    if [[ $4 == 1 ]]; then
        printf ' %s' "$(pct_text "$u" "$5" "$3")"
    fi
}

# Truncate to an integer and clamp to 0–100.
normalize_pct() {
    local v=${1%.*}
    if [[ ! $v =~ ^-?[0-9]+$ ]]; then
        return 1
    fi
    if [[ $v == -* ]]; then
        v=0
    fi
    v=$((10#$v))
    if ((v > 100)); then
        v=100
    fi
    printf '%d' "$v"
}

bar() {
    local u=$1 width=$2 hue=$3 used_cells filled i cells=''
    used_cells=$(((u * width + 50) / 100))
    if [[ $HUD_BAR_MODE == drain ]]; then
        filled=$((width - used_cells))
    else
        filled=$used_cells
    fi
    for ((i = 0; i < width; i++)); do
        if ((i < filled)); then
            cells+=$HUD_GLYPH_FULL
        else
            cells+=$HUD_GLYPH_EMPTY
        fi
    done
    paint "38;5;$hue" "$cells"
}

pct_text() {
    local u=$1 pad=$2 hue=$3 value sgr=''
    if [[ $HUD_PCT_MODE == left ]]; then
        value=$((100 - u))
    else
        value=$u
    fi
    case $HUD_PCT_COLOR in
        severity) sgr=$(severity_sgr "$u") ;;
        bar) sgr="38;5;$hue" ;;
    esac
    paint "$sgr" "$(printf '%*d%%' "$pad" "$value")"
}

severity_sgr() {
    if (($1 >= HUD_CRIT_AT)); then
        printf 31
    elif (($1 >= HUD_WARN_AT)); then
        printf 33
    else
        printf 32
    fi
}

pct_shown() {
    local override="HUD_SHOW_PCT_$1"
    printf '%s' "${!override:-$HUD_SHOW_PCT}"
}

# ── limit lines ────────────────────────────────────────────────────────────
render_sess() {
    render_limit "$HUD_LABEL_SESS" "$IN_S5" "$IN_R5" "$HUD_HUE_SESS" "$(pct_shown SESS)"
}

render_week() {
    render_limit "$HUD_LABEL_WEEK" "$IN_S7" "$IN_R7" "$HUD_HUE_WEEK" "$(pct_shown WEEK)"
}

# render_limit LABEL RAW_USED RESETS_AT HUE SHOW_PCT
render_limit() {
    local body reset='' resets_at=${3%.*}
    if ! body=$(meter_body "$2" "$HUD_BAR_WIDTH" "$4" "$5" 3); then
        return
    fi
    if [[ $HUD_SHOW_RESET == 1 && $resets_at =~ ^[0-9]+$ ]]; then
        reset=" $(paint 2 "↻$(countdown "$resets_at")")"
    fi
    if [[ -n $body$reset ]]; then
        printf '%s%s%s' "$(label "$1")" "$body" "$reset"
    fi
}

countdown() {
    local now d
    printf -v now '%(%s)T' -1
    d=$(($1 - now))
    if ((d < 0)); then
        d=0
    fi
    if ((d >= 86400)); then
        printf '%dd%dh' $((d / 86400)) $((d % 86400 / 3600))
    elif ((d >= 3600)); then
        printf '%dh%02dm' $((d / 3600)) $((d % 3600 / 60))
    else
        printf '%dm' $((d / 60))
    fi
}

# ── cash line (gateway spend limits only) ──────────────────────────────────
render_cash() {
    local body usd=''
    if ! body=$(meter_body "$IN_SL" "$HUD_BAR_WIDTH" "$HUD_HUE_CASH" "$(pct_shown CASH)" 3); then
        return
    fi
    if [[ $HUD_SHOW_CASH_USD == 1 && $IN_SL_LEFT =~ ^[0-9.eE+-]+$ ]]; then
        usd=" $(paint 2 "\$$(whole_dollars "$IN_SL_LEFT")")"
    fi
    if [[ -n $body$usd ]]; then
        printf '%s%s%s' "$(label "$HUD_LABEL_CASH")" "$body" "$usd"
    fi
}

# Round to whole dollars; an overspent limit shows $0.
whole_dollars() {
    if [[ $1 == -* ]]; then
        printf 0
    else
        printf '%.0f' "$1"
    fi
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
