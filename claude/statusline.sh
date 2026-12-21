#!/usr/bin/env bash
# Claude Code status line: compact, multi-line, narrow-terminal friendly (~36 cols).
in=$(cat)
j() { jq -r "$1 // empty" <<<"$in" 2>/dev/null; }

# ── colors ──
R=$'\e[0m'; DIM=$'\e[2m'; B=$'\e[1m'
BLU=$'\e[34m'; CYN=$'\e[36m'; MAG=$'\e[35m'; GRN=$'\e[32m'; YEL=$'\e[33m'; RED=$'\e[31m'
SEP="${DIM}│${R}"

# percent remaining
lft() { local p=${1%.*}; ((p>100))&&p=100; printf %d $((100-p)); }

# color by percent used (green <50, yellow <80, red ≥80)
pc() { local p=${1%.*}; ((p>=80)) && printf %s "$RED" || { ((p>=50)) && printf %s "$YEL" || printf %s "$GRN"; }; }

# per-bar hues (256-color); the % number keeps the green/yellow/red warning
C_CTX=$'\e[38;5;80m'; C_SESS=$'\e[38;5;114m'; C_WEEK=$'\e[38;5;75m'; C_SPEND=$'\e[38;5;176m'

# bar <pct-used> <width> <color> — HP style: full when nothing used, drains as usage grows
bar() {
  local p=${1%.*} w=${2:-10} f i s=""; ((p<0))&&p=0; ((p>100))&&p=100
  f=$(( w - (p*w+50)/100 ))
  for ((i=0;i<w;i++)); do ((i<f)) && s+="█" || s+="░"; done
  printf '%s%s%s' "$3" "$s" "$R"
}

# time until epoch seconds → "2h14m" / "3d4h"
until_() {
  local t=$1 now d; [[ -z $t ]] && return; now=$(date +%s); d=$((t-now)); ((d<0))&&d=0
  if ((d>=86400)); then printf '%dd%dh' $((d/86400)) $((d%86400/3600))
  elif ((d>=3600)); then printf '%dh%02dm' $((d/3600)) $((d%3600/60))
  else printf '%dm' $((d/60)); fi
}

# ── line 1: path + git ──
cwd=$(j .workspace.current_dir); [[ -z $cwd ]] && cwd=$PWD
p=${cwd/#$HOME/\~}
# shorten long paths: keep first + last two segments
if ((${#p} > 30)); then
  IFS=/ read -ra seg <<<"$p"; n=${#seg[@]}
  ((n>3)) && p="${seg[0]}/…/${seg[n-2]}/${seg[n-1]}"
fi
line1="${BLU}${B}${p}${R}"
if br=$(git -C "$cwd" --no-optional-locks symbolic-ref --short -q HEAD 2>/dev/null || git -C "$cwd" --no-optional-locks rev-parse --short HEAD 2>/dev/null); then
  dirty=""; [[ -n $(git -C "$cwd" --no-optional-locks status --porcelain -uno 2>/dev/null | head -1) ]] && dirty="${YEL}*${R}"
  line1+=" ${SEP} ${MAG}⎇ ${br}${R}${dirty}"
fi

# ── line 2: model · context · cost · duration ──
model=$(j .model.display_name)
ctx=$(j .context_window.used_percentage)
cost=$(j .cost.total_cost_usd)
dur=$(j .cost.total_duration_ms)
line2="${CYN}${model:-?}${R}"
[[ -n $ctx ]] && line2+=" ${SEP} ctx $(bar "$ctx" 6 "$C_CTX") $(pc "$ctx")$(lft "$ctx")%${R}"
[[ -n $cost ]] && line2+=" ${SEP} ${DIM}\$$(printf %.2f "$cost")${R}"
[[ -n $dur ]] && line2+=" ${DIM}$((dur/60000))m${R}"

# ── lines 3-4: rate limits ──
limit_line() { # label pct reset color
  [[ -z $2 ]] && return
  printf '%s %s %s%3d%%%s %s↻%s%s' "$1" "$(bar "$2" 10 "$4")" "$(pc "$2")" "$(lft "$2")" "$R" "$DIM" "$(until_ "$3")" "$R"
}
s5=$(j .rate_limits.five_hour.used_percentage);  r5=$(j .rate_limits.five_hour.resets_at)
s7=$(j .rate_limits.seven_day.used_percentage);  r7=$(j .rate_limits.seven_day.resets_at)
line3=$(limit_line "sess" "$s5" "$r5" "$C_SESS")
line4=$(limit_line "week" "$s7" "$r7" "$C_WEEK")

# ── line 5: spend limit (only when one is set; weekly is already on line 4) ──
sl=$(j .rate_limits.spend_limit.used_percentage)
if [[ -n $sl ]]; then
  left=$((100-${sl%.*})); used=$(j .rate_limits.spend_limit.used_usd); lim=$(j .rate_limits.spend_limit.limit_usd)
  line5="cash $(bar "$sl" 10 "$C_SPEND") $(pc "$sl")$(printf %3d "$left")%${R}"
  [[ -n $lim ]] && line5+=" ${DIM}\$$(awk "BEGIN{printf \"%.0f\", $lim-${used:-0}}")${R}"
fi

printf '%s\n' "$line1" "$line2"
[[ -n $line3 ]] && printf '%s\n' "$line3"
[[ -n $line4 ]] && printf '%s\n' "$line4"
[[ -n $line5 ]] && printf '%s\n' "$line5"
exit 0
