#!/usr/bin/env bash
# Offline tests for yazi, starship, gopass, ghostty, chroncal, dtop, gh, glow,
# jrnl, claude, herdr, omp, xdg, dux, nb, git, gnupg, ssh, niri, shell, aliases, env and taskdog.
#
# Every case runs with HOME and XDG_CONFIG_HOME in a fresh temp dir, so no
# real user config is touched. PATH is built from scratch with fakes for
# sudo, apt-get, dpkg-query, pacman and the component binaries; nothing is
# installed or downloaded.
set -u

REPO=$(cd -- "$(dirname -- "$0")/.." && pwd)
JUST=${JUST:-$(command -v just)} || { echo "FAIL just is not installed"; exit 1; }
base=${TMPDIR:-/tmp}
tmp=$(mktemp -d "$base/test_components.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
status=0
out= code=0

pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; printf '%s\n' "$out" | sed 's/^/    /'; [[ -f ${home:-}/calls.log ]] && sed 's/^/    log: /' "$home/calls.log"; status=1; }
has() { printf '%s\n' "$out" | grep -qF -- "$1"; }
logged() { grep -qxF -- "$1" "$home/calls.log"; }
no_pkg_calls() { ! grep -qE '^(sudo|apt-get|pacman) ' "$home/calls.log"; }
check() { if eval "$2"; then pass "$1"; else fail "$1"; fi; }

# --- PATH without real package managers or tested tools ----------------------
sys=$tmp/sys
mkdir -p "$sys"
for f in /usr/bin/*; do
    case ${f##*/} in yazi | starship | gopass | ghostty | chroncal | dtop | gh | glow | jrnl | claude | herdr | omp | nb | niri | ssh | gpg-agent | taskdog | taskdog-mcp | pipx | sudo | apt-get | dpkg-query | pacman) continue ;; esac
    ln -s "$f" "$sys/${f##*/}"
done
ln -sf "$JUST" "$sys/just"
if node=$(command -v node); then ln -sf "$node" "$sys/node"; fi

# --- fakes -------------------------------------------------------------------
fakes=$tmp/fakes
mkdir -p "$fakes/common" "$fakes/deb" "$fakes/arch" "$fakes/bins"
for tool in yazi starship ghostty chroncal dtop; do
    printf '#!/bin/sh\necho "%s 99.0 (fake)"\n' "$tool" >"$fakes/bins/$tool"
    chmod +x "$fakes/bins/$tool"
done
cat >"$fakes/bins/gopass" <<'EOF'
#!/bin/sh
case $1 in
process)
    echo "gopass process $2" >>"$CALLS"
    sed -E 's/\{\{ *getpw *"([^"]+)" *\}\}/secret-\1/g' "$2"
    ;;
*)
    echo "gopass 99.0 (fake)"
    ;;
esac
EOF
chmod +x "$fakes/bins/gopass"
cat >"$fakes/bins/pipx" <<'EOF'
#!/bin/sh
echo "pipx $*" >>"$CALLS"
db="$HOME/.pipx-installed"
case $1 in
list) [ -f "$db" ] && cat "$db" ;;
install)
    echo "$2 99.0" >>"$db"
    case $2 in
    taskdog-ui) printf '#!/bin/sh\necho taskdog\n' >"$HOME/bin/taskdog"; chmod +x "$HOME/bin/taskdog" ;;
    taskdog-mcp) printf '#!/bin/sh\necho taskdog-mcp\n' >"$HOME/bin/taskdog-mcp"; chmod +x "$HOME/bin/taskdog-mcp" ;;
    esac ;;
uninstall)
    sed "/^$2 /d" "$db" >"$db.new" 2>/dev/null || :
    mv "$db.new" "$db"
    case $2 in
    taskdog-ui) rm -f "$HOME/bin/taskdog" ;;
    taskdog-mcp) rm -f "$HOME/bin/taskdog-mcp" ;;
    esac ;;
*) exit 1 ;;
esac
EOF
chmod +x "$fakes/bins/pipx"
ln -sf "$fakes/bins/pipx" "$fakes/bins/python-pipx"
cat >"$fakes/common/sudo" <<'EOF'
#!/bin/sh
echo "sudo $*" >>"$CALLS"
[ "$1" != -v ] || exit 0
exec "$@"
EOF
cat >"$fakes/deb/dpkg-query" <<'EOF'
#!/bin/sh
pkg=$(eval echo "\${$#}")
grep -qx -- "$pkg" "$FAKE_DB" 2>/dev/null || exit 1
printf 'install ok installed'
EOF
cat >"$fakes/deb/apt-get" <<'EOF'
#!/bin/sh
echo "apt-get $*" >>"$CALLS"
if [ "$1" = remove ]; then
    shift
    for p in "$@"; do
        case $p in -*) continue ;; esac
        grep -vx -- "$p" "$FAKE_DB" >"$FAKE_DB.new" || :
        mv "$FAKE_DB.new" "$FAKE_DB"
        rm -f "$HOME/bin/$p"
    done
    exit 0
fi
[ "$1" = install ] || exit 1
shift
for a in "$@"; do [ "$a" = --download-only ] && exit 0; done
for p in "$@"; do
    case $p in -*) continue ;; esac
    echo "$p" >>"$FAKE_DB"
    [ -f "$FAKE_BINS/$p" ] && cp "$FAKE_BINS/$p" "$HOME/bin/$p" || true
done
exit 0
EOF
cat >"$fakes/arch/pacman" <<'EOF'
#!/bin/sh
echo "pacman $*" >>"$CALLS"
case $1 in
-Q) grep -qx -- "$2" "$FAKE_DB" 2>/dev/null ;;
-Sw) exit 0 ;;
-R)
    shift
    for p in "$@"; do
        case $p in -*) continue ;; esac
        grep -vx -- "$p" "$FAKE_DB" >"$FAKE_DB.new" || :
        mv "$FAKE_DB.new" "$FAKE_DB"
        rm -f "$HOME/bin/$p"
    done ;;
-S)
    shift
    for p in "$@"; do
        case $p in -*) continue ;; esac
        echo "$p" >>"$FAKE_DB"
        [ -f "$FAKE_BINS/$p" ] && cp "$FAKE_BINS/$p" "$HOME/bin/$p"
        if [ "$p" = python-pipx ]; then cp "$FAKE_BINS/pipx" "$HOME/bin/pipx"; fi
    done ;;
*) exit 1 ;;
esac
EOF
chmod +x "$fakes/common/"* "$fakes/deb/"* "$fakes/arch/"*

ed_append=$tmp/editor-append
cat >"$ed_append" <<'EOF'
#!/bin/sh
printf '\n# edited\n' >>"$1"
EOF
ed_break=$tmp/editor-break
cat >"$ed_break" <<'EOF'
#!/bin/sh
printf '\nif then\n' >>"$1"
EOF
chmod +x "$ed_append" "$ed_break"

fresh() {
    os=$1
    home=$(mktemp -d "$tmp/home.XXXXXX")
    mkdir -p "$home/bin" "$home/.config"
    : >"$home/calls.log"
    : >"$home/installed"
}
path_for() {
    case $os in
    debian) echo "$home/bin:$fakes/common:$fakes/deb:$sys" ;;
    arch)   echo "$home/bin:$fakes/common:$fakes/arch:$sys" ;;
    esac
}
rj_path() {
    local file=$1; shift
    local -a vars=()
    while [[ $1 != -- ]]; do vars+=("$1"); shift; done
    shift
    out=$(env HOME="$home" XDG_CONFIG_HOME="$home/.config" \
        XDG_STATE_HOME="$home/.local/state" PATH="$(path_for)" \
        CALLS="$home/calls.log" FAKE_DB="$home/installed" FAKE_BINS="$fakes/bins" \
        DOTFILES_HEALTH_VERBOSE=1 \
        "${vars[@]}" "$JUST" --justfile "$file" "$@" 2>&1)
    code=$?
}
rj() {
    local dir=$1; shift
    rj_path "$REPO/$dir/justfile" "$@"
}

# --- yazi --------------------------------------------------------------------
fresh debian
rj yazi -- packages
check 'yazi packages: yazi when missing' '[[ $code -eq 0 && $out == yazi ]] && no_pkg_calls'
rj yazi DOTFILES_YES=1 -- pull
check 'yazi pull: downloads only with -y' '[[ $code -eq 0 ]] && logged "sudo apt-get install -y --download-only yazi" && [[ ! -e $home/bin/yazi && ! -e $home/.config/yazi ]]'
fresh debian
rj yazi DOTFILES_YES=1 -- install
check 'yazi install: apt-get -y yazi and links all 4 files' \
    '[[ $code -eq 0 && $(readlink "$home/.config/yazi/keymap.toml") == "$REPO/yazi/keymap.toml" && $(readlink "$home/.config/yazi/yazi.toml") == "$REPO/yazi/yazi.toml" && $(readlink "$home/.config/yazi/theme.toml") == "$REPO/yazi/theme.toml" && $(readlink "$home/.config/yazi/vfs.toml") == "$REPO/yazi/vfs.toml" && ! -e $home/.config/yazi/justfile ]] && logged "sudo apt-get install -y yazi"'
rj yazi -- install
check 'yazi install again: no package call, links kept' '[[ $code -eq 0 ]] && [[ $(grep -c "^apt-get install" "$home/calls.log") -eq 1 ]]'
rj yazi -- health
check 'yazi doctor after install: no problems' '[[ $code -eq 0 ]] && has "ok:   yazi 99.0 (fake)" && has "no problems found"'
rj yazi YAZI_CONFIG_HOME=/elsewhere -- health
check 'yazi doctor: YAZI_CONFIG_HOME elsewhere fails' '[[ $code -ne 0 ]] && has "YAZI_CONFIG_HOME=/elsewhere"'
rj yazi -- uninstall
check 'yazi uninstall: removes links and package' \
    '[[ $code -eq 0 && ! -L $home/.config/yazi/yazi.toml && ! -e $home/bin/yazi ]] && logged "sudo apt-get remove yazi"'
fresh debian
mkdir -p "$home/.config/yazi" && echo mine >"$home/.config/yazi/vfs.toml"
rj yazi -- install
check 'yazi install: refuses foreign file before any link or package call' \
    '[[ $code -ne 0 && ! -L $home/.config/yazi/keymap.toml && $(cat "$home/.config/yazi/vfs.toml") == mine ]] && no_pkg_calls'
rj yazi -- uninstall
check 'yazi uninstall: leaves foreign file alone' '[[ $code -eq 0 && $(cat "$home/.config/yazi/vfs.toml") == mine ]] && has "skip:"'
fresh arch
rj yazi DOTFILES_YES=1 -- install
check 'yazi arch install: pacman --noconfirm' '[[ $code -eq 0 && -x $home/bin/yazi ]] && logged "sudo pacman -S --needed --noconfirm yazi"'
fresh debian
mkdir -p "$home/.config/yazi"
for f in keymap.toml theme.toml vfs.toml yazi.toml; do cp "$REPO/yazi/$f" "$home/.config/yazi/$f"; done
rj yazi -- install
check 'yazi install: relinks identical copied config files without confirmation' \
    '[[ $code -eq 0 && $(readlink "$home/.config/yazi/keymap.toml") == "$REPO/yazi/keymap.toml" && $(readlink "$home/.config/yazi/theme.toml") == "$REPO/yazi/theme.toml" && $(readlink "$home/.config/yazi/vfs.toml") == "$REPO/yazi/vfs.toml" && $(readlink "$home/.config/yazi/yazi.toml") == "$REPO/yazi/yazi.toml" ]] && has "relinked: $home/.config/yazi/keymap.toml -> $REPO/yazi/keymap.toml" && ! has "refusing"'
rj yazi -- health
check 'yazi health after relinking identical copies: no problems' '[[ $code -eq 0 ]] && has "no problems found"'
fresh debian
mkdir -p "$home/.config/yazi" && echo mine >"$home/.config/yazi/theme.toml"
rj_path "$REPO/yazi/justfile" DOTFILES_YES=1 -- install
check 'yazi install: backs up differing file and links all targets' \
    '[[ $code -eq 0 && $(readlink "$home/.config/yazi/theme.toml") == "$REPO/yazi/theme.toml" && $(cat "$(ls "$home"/.config/yazi/theme.toml.*.bak | head -n1)") == mine && -L $home/.config/yazi/keymap.toml ]] && has "changed: backup $home/.config/yazi/theme.toml."'

# --- starship ----------------------------------------------------------------
fresh debian
rj starship -- packages
check 'starship packages: starship when missing' '[[ $code -eq 0 && $out == starship ]] && no_pkg_calls'
rj starship DOTFILES_YES=1 -- pull
check 'starship pull: downloads only with -y' '[[ $code -eq 0 ]] && logged "sudo apt-get install -y --download-only starship" && [[ ! -e $home/bin/starship ]]'
fresh debian
rj starship DOTFILES_YES=1 -- install
check 'starship install: apt-get -y starship and links starship.toml' \
    '[[ $code -eq 0 && $(readlink "$home/.config/starship.toml") == "$REPO/starship/config" ]] && logged "sudo apt-get install -y starship"'
rj starship -- health
check 'starship doctor after install: no problems' '[[ $code -eq 0 ]] && has "ok:   starship 99.0 (fake)" && has "no problems found"'
rj starship STARSHIP_CONFIG=/elsewhere -- health
check 'starship doctor: STARSHIP_CONFIG elsewhere fails' '[[ $code -ne 0 ]] && has "STARSHIP_CONFIG=/elsewhere"'
rj starship -- uninstall
check 'starship uninstall: removes link and package' \
    '[[ $code -eq 0 && ! -L $home/.config/starship.toml && ! -e $home/bin/starship ]] && logged "sudo apt-get remove starship"'
fresh debian
echo mine >"$home/.config/starship.toml"
rj starship -- install
check 'starship install: refuses foreign file before package call' \
    '[[ $code -ne 0 && $(cat "$home/.config/starship.toml") == mine ]] && no_pkg_calls'
fresh arch
rj starship DOTFILES_YES=1 -- install
check 'starship arch install: pacman --noconfirm' '[[ $code -eq 0 && -x $home/bin/starship ]] && logged "sudo pacman -S --needed --noconfirm starship"'

# --- gopass ------------------------------------------------------------------
fresh debian
rj gopass -- packages
check 'gopass packages: gopass when missing' '[[ $code -eq 0 && $out == gopass ]] && no_pkg_calls'
rj gopass DOTFILES_YES=1 -- pull
check 'gopass pull: downloads only with -y' '[[ $code -eq 0 ]] && logged "sudo apt-get install -y --download-only gopass" && [[ ! -e $home/bin/gopass ]]'
fresh debian
rj gopass DOTFILES_YES=1 -- install
check 'gopass install: apt-get -y gopass and links config only' \
    '[[ $code -eq 0 && $(readlink "$home/.config/gopass/config") == "$REPO/gopass/config" && ! -e $home/.config/gopass/reset-gopass.sh ]] && logged "sudo apt-get install -y gopass"'
rj gopass -- health
check 'gopass doctor after install: no problems' '[[ $code -eq 0 ]] && has "ok:   gopass 99.0 (fake)" && has "no problems found"'
rj gopass GOPASS_CONFIG=/elsewhere -- health
check 'gopass doctor: GOPASS_CONFIG elsewhere fails' '[[ $code -ne 0 ]] && has "GOPASS_CONFIG=/elsewhere"'
rj gopass -- uninstall
check 'gopass uninstall: removes link and package' \
    '[[ $code -eq 0 && ! -L $home/.config/gopass/config && ! -e $home/bin/gopass ]] && logged "sudo apt-get remove gopass"'
fresh debian
mkdir -p "$home/.config/gopass" && echo mine >"$home/.config/gopass/config"
rj gopass -- install
check 'gopass install: refuses foreign file before package call' \
    '[[ $code -ne 0 && $(cat "$home/.config/gopass/config") == mine ]] && no_pkg_calls'
fresh arch
rj gopass DOTFILES_YES=1 -- install
check 'gopass arch install: pacman --noconfirm' '[[ $code -eq 0 && -x $home/bin/gopass ]] && logged "sudo pacman -S --needed --noconfirm gopass"'

# --- ghostty (config-only) ---------------------------------------------------
fresh debian
rj ghostty -- install
check 'ghostty install: links config and themes without justfile or pkg calls' \
    '[[ $code -eq 0 && $(readlink "$home/.config/ghostty/config") == "$REPO/ghostty/config" && $(readlink "$home/.config/ghostty/themes") == "$REPO/ghostty/themes" && ! -e $home/.config/ghostty/justfile ]] && no_pkg_calls'
rj ghostty -- health
check 'ghostty doctor: warns when binary absent, still exits 0' \
    '[[ $code -eq 0 ]] && has "warn: ghostty is not on PATH" && has "no problems found"'
cp "$fakes/bins/ghostty" "$home/bin/ghostty"
rj ghostty -- health
check 'ghostty doctor: ok when binary present' '[[ $code -eq 0 ]] && has "ok:   ghostty 99.0 (fake)"'
rj ghostty -- uninstall
check 'ghostty uninstall: removes both links' '[[ $code -eq 0 && ! -L $home/.config/ghostty/config && ! -L $home/.config/ghostty/themes ]]'
fresh debian
mkdir -p "$home/.config/ghostty" && echo mine >"$home/.config/ghostty/themes"
rj ghostty -- install
check 'ghostty install: refuses foreign target without partial link' \
    '[[ $code -ne 0 && ! -L $home/.config/ghostty/config && $(cat "$home/.config/ghostty/themes") == mine ]]'

# --- chroncal (config-only) --------------------------------------------------
fresh debian
rj chroncal -- install
check 'chroncal install: links config.toml without pkg calls' \
    '[[ $code -eq 0 && $(readlink "$home/.config/chroncal/config.toml") == "$REPO/chroncal/config.toml" && ! -e $home/.config/chroncal/justfile ]] && no_pkg_calls'
rj chroncal -- health
check 'chroncal doctor: warns when binary absent, exits 0' \
    '[[ $code -eq 0 ]] && has "warn: chroncal is not on PATH" && has "no problems found"'
rj chroncal -- uninstall
check 'chroncal uninstall: removes link' '[[ $code -eq 0 && ! -L $home/.config/chroncal/config.toml ]]'
rj chroncal -- health
check 'chroncal doctor after uninstall: fails missing link' '[[ $code -ne 0 ]] && has "1 problem(s) found"'

# --- dtop (config-only) ------------------------------------------------------
fresh debian
rj dtop -- install
check 'dtop install: links config.yml without pkg calls' \
    '[[ $code -eq 0 && $(readlink "$home/.config/dtop/config.yml") == "$REPO/dtop/config.yml" && ! -e $home/.config/dtop/justfile ]] && no_pkg_calls'
rj dtop -- health
check 'dtop doctor: warns when binary absent, exits 0' \
    '[[ $code -eq 0 ]] && has "warn: dtop is not on PATH" && has "no problems found"'
rj dtop -- uninstall
check 'dtop uninstall: removes link' '[[ $code -eq 0 && ! -L $home/.config/dtop/config.yml ]]'

# --- gh (config-only) --------------------------------------------------------
fresh debian
rj gh -- install
check 'gh install: links config.yml without pkg calls' \
    '[[ $code -eq 0 && $(readlink "$home/.config/gh/config.yml") == "$REPO/gh/config.yml" ]] && no_pkg_calls'
rj gh -- health
check 'gh doctor: warns when binary absent, link ok, exits 0' \
    '[[ $code -eq 0 ]] && has "warn: gh is not on PATH" && has "no problems found"'
rj gh GH_CONFIG_DIR=/elsewhere -- health
check 'gh doctor: GH_CONFIG_DIR elsewhere fails' \
    '[[ $code -ne 0 ]] && has "GH_CONFIG_DIR=/elsewhere"'
rj gh -- uninstall
check 'gh uninstall: removes link' '[[ $code -eq 0 && ! -L $home/.config/gh/config.yml ]]'
fresh debian
mkdir -p "$home/.config/gh" && echo mine >"$home/.config/gh/config.yml"
rj gh -- install
check 'gh install: refuses foreign config.yml' \
    '[[ $code -ne 0 && $(cat "$home/.config/gh/config.yml") == mine ]]'

# --- glow (config-only) ------------------------------------------------------
fresh debian
rj glow -- install
check 'glow install: links config.yml to glow.yml without pkg calls' \
    '[[ $code -eq 0 && $(readlink "$home/.config/glow/glow.yml") == "$REPO/glow/config.yml" ]] && no_pkg_calls'
rj glow -- health
check 'glow doctor: warns when binary absent, exits 0' \
    '[[ $code -eq 0 ]] && has "warn: glow is not on PATH" && has "no problems found"'
rj glow -- uninstall
check 'glow uninstall: removes link' '[[ $code -eq 0 && ! -L $home/.config/glow/glow.yml ]]'
fresh debian
mkdir -p "$home/.config/glow" && echo mine >"$home/.config/glow/glow.yml"
rj glow -- install
check 'glow install: refuses foreign glow.yml' \
    '[[ $code -ne 0 && $(cat "$home/.config/glow/glow.yml") == mine ]]'

# --- jrnl (config-only) ------------------------------------------------------
fresh debian
rj jrnl -- install
check 'jrnl install: links jrnl.yaml without pkg calls' \
    '[[ $code -eq 0 && $(readlink "$home/.config/jrnl/jrnl.yaml") == "$REPO/jrnl/jrnl.yaml" ]] && no_pkg_calls'
rj jrnl -- health
check 'jrnl doctor: warns when binary absent, exits 0' \
    '[[ $code -eq 0 ]] && has "warn: jrnl is not on PATH" && has "no problems found"'
rj jrnl -- uninstall
check 'jrnl uninstall: removes link' '[[ $code -eq 0 && ! -L $home/.config/jrnl/jrnl.yaml ]]'
fresh debian
mkdir -p "$home/.config/jrnl" && echo mine >"$home/.config/jrnl/jrnl.yaml"
rj jrnl -- install
check 'jrnl install: refuses foreign jrnl.yaml' \
    '[[ $code -ne 0 && $(cat "$home/.config/jrnl/jrnl.yaml") == mine ]]'

# --- claude (config-only) ----------------------------------------------------
fresh debian
rj claude -- install
check 'claude install: links statusline.sh without pkg calls' \
    '[[ $code -eq 0 && $(readlink "$home/.claude/statusline.sh") == "$REPO/claude/statusline.sh" ]] && no_pkg_calls'
rj claude -- health
check 'claude doctor: warns when binary absent, syntax and link ok' \
    '[[ $code -eq 0 ]] && has "warn: claude is not on PATH" && has "syntax ok in" && has "no problems found"'
rj claude -- uninstall
check 'claude uninstall: removes link' '[[ $code -eq 0 && ! -L $home/.claude/statusline.sh ]]'
fresh debian
mkdir -p "$home/.claude" && echo mine >"$home/.claude/statusline.sh"
rj claude -- install
check 'claude install: refuses foreign statusline.sh' \
    '[[ $code -ne 0 && $(cat "$home/.claude/statusline.sh") == mine ]]'
cp -R "$REPO/claude" "$tmp/claude-ok"
cp -R "$REPO/claude" "$tmp/claude-bad"
fresh debian
rj_path "$tmp/claude-ok/justfile" VISUAL="$ed_append" EDITOR="$ed_append" -- edit
check 'claude edit: editor runs and syntax check passes' \
    '[[ $code -eq 0 && $(grep -cx "# edited" "$tmp/claude-ok/statusline.sh") -eq 1 ]] && has "valid shell syntax"'
rj_path "$tmp/claude-bad/justfile" VISUAL="$ed_break" EDITOR="$ed_break" -- edit
check 'claude edit: syntax error fails and keeps the edit' \
    '[[ $code -ne 0 && $(grep -cx "if then" "$tmp/claude-bad/statusline.sh") -eq 1 ]] && has "syntax error"'

# --- herdr (config-only) -----------------------------------------------------
fresh debian
rj herdr -- install
check 'herdr install: links config.toml without pkg calls' \
    '[[ $code -eq 0 && $(readlink "$home/.config/herdr/config.toml") == "$REPO/herdr/config.toml" ]] && no_pkg_calls'
rj herdr -- health
check 'herdr doctor: warns when binary absent, TOML and link ok' \
    '[[ $code -eq 0 ]] && has "warn: herdr is not on PATH" && has "TOML syntax ok" && has "no problems found"'
rj herdr HERDR_CONFIG_PATH=/elsewhere -- health
check 'herdr doctor: HERDR_CONFIG_PATH elsewhere fails' \
    '[[ $code -ne 0 ]] && has "HERDR_CONFIG_PATH=/elsewhere"'
rj herdr -- uninstall
check 'herdr uninstall: removes link' '[[ $code -eq 0 && ! -L $home/.config/herdr/config.toml ]]'
fresh debian
mkdir -p "$home/.config/herdr" && echo mine >"$home/.config/herdr/config.toml"
rj herdr -- install
check 'herdr install: refuses foreign config.toml' \
    '[[ $code -ne 0 && $(cat "$home/.config/herdr/config.toml") == mine ]]'
cp -R "$REPO/herdr" "$tmp/herdr-ok"
cp -R "$REPO/herdr" "$tmp/herdr-bad"
fresh debian
rj_path "$tmp/herdr-ok/justfile" VISUAL="$ed_append" EDITOR="$ed_append" -- edit
check 'herdr edit: editor runs and TOML check passes' \
    '[[ $code -eq 0 && $(grep -cx "# edited" "$tmp/herdr-ok/config.toml") -eq 1 ]] && has "valid TOML syntax"'
rj_path "$tmp/herdr-bad/justfile" VISUAL="$ed_break" EDITOR="$ed_break" -- edit
check 'herdr edit: TOML error fails and keeps the edit' \
    '[[ $code -ne 0 && $(grep -cx "if then" "$tmp/herdr-bad/config.toml") -eq 1 ]] && has "TOML syntax error"'

# --- omp ---------------------------------------------------------------------
yaml_missing=
if ! PATH=$sys python3 -c 'import yaml' 2>/dev/null; then
    yaml_missing=1
fi
fresh debian
rj omp -- packages
if [[ -n $yaml_missing ]]; then
    check 'omp packages: python3-yaml when missing' '[[ $code -eq 0 && $out == python3-yaml ]] && no_pkg_calls'
else
    check 'omp packages: empty when yaml is available' '[[ $code -eq 0 && -z $out ]] && no_pkg_calls'
fi
if [[ -n $yaml_missing ]]; then
    rj omp DOTFILES_YES=1 -- pull
    check 'omp pull: downloads python3-yaml without installing' \
        '[[ $code -eq 0 ]] && logged "sudo apt-get install -y --download-only python3-yaml" && [[ ! -L $home/.omp/agent/config.yml ]]'
fi
fresh debian
rj omp DOTFILES_YES=1 -- install
if [[ -n $yaml_missing ]]; then
    check 'omp install: links config.yml, models.yml, and installs python3-yaml' \
        '[[ $code -eq 0 && $(readlink "$home/.omp/agent/config.yml") == "$REPO/omp/config.yml" && $(readlink "$home/.omp/agent/models.yml") == "$REPO/omp/models.yml" ]] && logged "sudo apt-get install -y python3-yaml"'
else
    check 'omp install: links config.yml and models.yml without pkg calls' \
        '[[ $code -eq 0 && $(readlink "$home/.omp/agent/config.yml") == "$REPO/omp/config.yml" && $(readlink "$home/.omp/agent/models.yml") == "$REPO/omp/models.yml" ]] && no_pkg_calls'
fi
rj omp -- health
check 'omp doctor: warns when binary absent, links ok' \
    '[[ $code -eq 0 ]] && has "warn: omp is not on PATH" && has "no problems found"'
printf '#!/bin/sh\necho "omp 99.0 (fake)"\n' >"$home/bin/omp"
chmod +x "$home/bin/omp"
rj omp -- health
check 'omp doctor: ok when binary present' \
    '[[ $code -eq 0 ]] && has "ok:   omp at $home/bin/omp" && has "no problems found"'
if ! PATH=$sys python3 -c 'import yaml' 2>/dev/null; then
    check 'omp doctor: missing yaml parser is a note, not a warning' \
        '[[ $code -eq 0 ]] && has "note: python3 yaml unavailable; skipped YAML validation" && ! has "warn: python3 yaml"'
fi
rj omp OMP_PROFILE=work -- health
check 'omp doctor: a non-default profile fails' \
    '[[ $code -ne 0 ]] && has "OMP_PROFILE=work" && has "links to"'
rj omp OMP_PROFILE=default -- health
check 'omp doctor: the default profile name is accepted' '[[ $code -eq 0 ]] && has "no problems found"'
rj omp PI_CODING_AGENT_DIR="$home/custom-agent" -- install
check 'omp install: PI_CODING_AGENT_DIR moves the links' \
    '[[ $code -eq 0 && $(readlink "$home/custom-agent/config.yml") == "$REPO/omp/config.yml" && $(readlink "$home/custom-agent/models.yml") == "$REPO/omp/models.yml" ]]'
rj omp PI_CODING_AGENT_DIR="$home/custom-agent" -- uninstall
check 'omp uninstall: removes both links from the custom directory' \
    '[[ $code -eq 0 && ! -L $home/custom-agent/config.yml && ! -L $home/custom-agent/models.yml ]]'
rj omp -- uninstall
check 'omp uninstall: removes both links, leaves PyYAML' \
    '[[ $code -eq 0 && ! -L $home/.omp/agent/config.yml && ! -L $home/.omp/agent/models.yml ]] && ! logged "sudo apt-get remove python3-yaml"'
fresh debian
mkdir -p "$home/.omp/agent" && echo mine >"$home/.omp/agent/models.yml"
rj omp -- install
check 'omp install: refuses foreign models.yml before any link or package call' \
    '[[ $code -ne 0 && ! -L $home/.omp/agent/config.yml && $(cat "$home/.omp/agent/models.yml") == mine ]] && no_pkg_calls'
rj omp -- health
check 'omp doctor: foreign models.yml and missing config.yml fail' \
    '[[ $code -ne 0 ]] && has "exists but is not a link" && has "config.yml is missing"'
rj omp -- uninstall
check 'omp uninstall: leaves foreign models.yml alone' \
    '[[ $code -eq 0 && $(cat "$home/.omp/agent/models.yml") == mine ]] && has "skip:"'
fresh arch
rj omp DOTFILES_YES=1 -- install
if [[ -n $yaml_missing ]]; then
    check 'omp arch install: pacman --noconfirm python-yaml and links' \
        '[[ $code -eq 0 && $(readlink "$home/.omp/agent/config.yml") == "$REPO/omp/config.yml" ]] && logged "sudo pacman -S --needed --noconfirm python-yaml"'
else
    check 'omp arch install: links without pkg calls when yaml is available' \
        '[[ $code -eq 0 && $(readlink "$home/.omp/agent/config.yml") == "$REPO/omp/config.yml" ]] && no_pkg_calls'
fi

# --- xdg (config-only) -------------------------------------------------------
fresh debian
rj xdg -- install
check 'xdg install: links dirs and portals.conf without pkg calls' \
    '[[ $code -eq 0 && $(readlink "$home/.config/user-dirs.dirs") == "$REPO/xdg/dirs" && $(readlink "$home/.config/xdg-desktop-portal/niri-portals.conf") == "$REPO/xdg/portals.conf" ]] && no_pkg_calls'
rj xdg -- health
check 'xdg doctor: no problems' '[[ $code -eq 0 ]] && has "no problems found"'
rj xdg -- uninstall
check 'xdg uninstall: removes both links' \
    '[[ $code -eq 0 && ! -L $home/.config/user-dirs.dirs && ! -L $home/.config/xdg-desktop-portal/niri-portals.conf ]]'
fresh debian
mkdir -p "$home/.config/xdg-desktop-portal" && echo mine >"$home/.config/xdg-desktop-portal/niri-portals.conf"
rj xdg -- install
check 'xdg install: refuses foreign portals.conf without linking user-dirs.dirs' \
    '[[ $code -ne 0 && ! -L $home/.config/user-dirs.dirs && $(cat "$home/.config/xdg-desktop-portal/niri-portals.conf") == mine ]]'
rj xdg -- uninstall
check 'xdg uninstall: leaves foreign portals.conf alone' \
    '[[ $code -eq 0 && $(cat "$home/.config/xdg-desktop-portal/niri-portals.conf") == mine ]] && has "skip:"'

# --- dux (config-only) -------------------------------------------------------
fresh debian
rj dux -- install
check 'dux install: links dankcal without pkg calls' \
    '[[ $code -eq 0 && $(readlink "$home/.config/dankcal") == "$REPO/dux/dankcal" ]] && no_pkg_calls'
rj dux -- health
check 'dux doctor: no problems' '[[ $code -eq 0 ]] && has "no problems found"'
rj dux -- uninstall
check 'dux uninstall: removes link' '[[ $code -eq 0 && ! -L $home/.config/dankcal ]]'
fresh debian
echo mine >"$home/.config/dankcal"
rj dux -- install
check 'dux install: refuses foreign target' '[[ $code -ne 0 && $(cat "$home/.config/dankcal") == mine ]]'

# --- nb (config-only) --------------------------------------------------------
fresh debian
rj nb -- install
check 'nb install: links cli.nbrc to ~/.nbrc without pkg calls' \
    '[[ $code -eq 0 && $(readlink "$home/.nbrc") == "$REPO/nb/cli.nbrc" ]] && no_pkg_calls'
rj nb -- health
check 'nb doctor: warns when nb absent, checks syntax, exits 0' \
    '[[ $code -eq 0 ]] && has "warn: nb is not on PATH" && has "syntax ok" && has "no problems found"'
rj nb -- uninstall
check 'nb uninstall: removes link' '[[ $code -eq 0 && ! -L $home/.nbrc ]]'
fresh debian
echo mine >"$home/.nbrc"
rj nb -- install
check 'nb install: refuses foreign ~/.nbrc' '[[ $code -ne 0 && $(cat "$home/.nbrc") == mine ]]'

# --- git (config-only) -------------------------------------------------------
fresh debian
rj git -- install
check 'git install: links config.toml to ~/.gitconfig without pkg calls' \
    '[[ $code -eq 0 && $(readlink "$home/.gitconfig") == "$REPO/git/config.toml" ]] && no_pkg_calls'
rj git -- health
check 'git doctor: checks git, link, and config syntax' \
    '[[ $code -eq 0 ]] && has "syntax ok" && has "no problems found"'
rj git GIT_CONFIG_GLOBAL=/elsewhere -- health
check 'git doctor: GIT_CONFIG_GLOBAL elsewhere fails' \
    '[[ $code -ne 0 ]] && has "GIT_CONFIG_GLOBAL=/elsewhere"'
rj git -- uninstall
check 'git uninstall: removes link' '[[ $code -eq 0 && ! -L $home/.gitconfig ]]'
fresh debian
echo mine >"$home/.gitconfig"
rj git -- install
check 'git install: refuses foreign ~/.gitconfig' '[[ $code -ne 0 && $(cat "$home/.gitconfig") == mine ]]'

# --- gnupg (config-only) -----------------------------------------------------
fresh debian
rj gnupg -- install
check 'gnupg install: creates ~/.gnupg mode 700 and links gpg-agent.conf' \
    '[[ $code -eq 0 && $(stat -c "%a" "$home/.gnupg") == 700 && $(readlink "$home/.gnupg/gpg-agent.conf") == "$REPO/gnupg/gpg-agent.conf" ]] && no_pkg_calls'
rj gnupg -- health
check 'gnupg doctor: warns when gpg-agent absent, mode 700 ok, exits 0' \
    '[[ $code -eq 0 ]] && has "warn: gpg-agent is not on PATH" && has "permissions are 700" && has "no problems found"'
rj gnupg GNUPGHOME=/elsewhere -- health
check 'gnupg doctor: GNUPGHOME elsewhere fails' \
    '[[ $code -ne 0 ]] && has "GNUPGHOME=/elsewhere"'
chmod 755 "$home/.gnupg"
rj gnupg -- health
check 'gnupg doctor: flags insecure ~/.gnupg permissions' \
    '[[ $code -ne 0 ]] && has "permissions are 755"'
chmod 700 "$home/.gnupg"
rj gnupg -- uninstall
check 'gnupg uninstall: removes link' '[[ $code -eq 0 && ! -L $home/.gnupg/gpg-agent.conf ]]'
fresh debian
mkdir -p -m 700 "$home/.gnupg" && echo mine >"$home/.gnupg/gpg-agent.conf"
rj gnupg -- install
check 'gnupg install: refuses foreign gpg-agent.conf' \
    '[[ $code -ne 0 && $(cat "$home/.gnupg/gpg-agent.conf") == mine ]]'

# --- ssh (config-only) -------------------------------------------------------
fresh debian
rj ssh -- install
check 'ssh install: creates ~/.ssh mode 700 and links config' \
    '[[ $code -eq 0 && $(stat -c "%a" "$home/.ssh") == 700 && $(readlink "$home/.ssh/config") == "$REPO/ssh/config" ]] && no_pkg_calls'
rj ssh -- health
check 'ssh doctor: warns when ssh absent, checks ~/.ssh mode, exits 0' \
    '[[ $code -eq 0 ]] && has "warn: ssh is not on PATH" && has "permissions are 700" && has "no problems found"'
chmod 755 "$home/.ssh"
rj ssh -- health
check 'ssh doctor: flags group/other accessible ~/.ssh' \
    '[[ $code -ne 0 ]] && has "permissions are 755"'
chmod 700 "$home/.ssh"
rj ssh -- uninstall
check 'ssh uninstall: removes link' '[[ $code -eq 0 && ! -L $home/.ssh/config ]]'
fresh debian
mkdir -p -m 700 "$home/.ssh" && echo mine >"$home/.ssh/config"
rj ssh -- install
check 'ssh install: refuses foreign ~/.ssh/config' \
    '[[ $code -ne 0 && $(cat "$home/.ssh/config") == mine ]]'
rm -rf "$tmp/ssh-perm"
mkdir -p "$tmp/ssh-perm/tools"
cp -R "$REPO/ssh" "$tmp/ssh-perm/ssh"
cp "$REPO/tools/install-links.sh" "$tmp/ssh-perm/tools/"
fresh debian
mkdir -p -m 700 "$home/.ssh"
ln -s "$tmp/ssh-perm/ssh/config" "$home/.ssh/config"
for mode in 664 644; do
    chmod "$mode" "$tmp/ssh-perm/ssh/config"
    rj_path "$tmp/ssh-perm/ssh/justfile" -- health
    check "ssh doctor: fails when source config is $mode" \
        "[[ $code -ne 0 ]] && has \"fail: $tmp/ssh-perm/ssh/config permissions are $mode\""
    rj_path "$tmp/ssh-perm/ssh/justfile" -- install
    check "ssh install: tightens source config $mode to 600" \
        "[[ $code -eq 0 && \$(stat -c '%a' '$tmp/ssh-perm/ssh/config') == 600 && \$(readlink '$home/.ssh/config') == '$tmp/ssh-perm/ssh/config' ]] && has \"permissions $mode -> 600\""
    rj_path "$tmp/ssh-perm/ssh/justfile" -- health
    check "ssh doctor: passes after install from $mode" \
        '[[ $code -eq 0 ]] && ! has "fail:"'
done

# --- niri (config-only) ------------------------------------------------------
fresh debian
rj niri -- install
check 'niri install: links config.kdl and dms without justfile or pkg calls' \
    '[[ $code -eq 0 && $(readlink "$home/.config/niri/config.kdl") == "$REPO/niri/config.kdl" && $(readlink "$home/.config/niri/dms") == "$REPO/niri/dms" && ! -e $home/.config/niri/justfile && ! -e $home/.config/niri/default.zip ]] && no_pkg_calls'
rj niri -- health
check 'niri doctor: warns when niri absent, outputs.kdl resolves, exits 0' \
    '[[ $code -eq 0 ]] && has "warn: niri is not on PATH" && has "outputs.kdl resolves" && has "no problems found"'
rj niri -- uninstall
check 'niri uninstall: removes both links' \
    '[[ $code -eq 0 && ! -L $home/.config/niri/config.kdl && ! -L $home/.config/niri/dms ]]'
fresh debian
mkdir -p "$home/.config/niri" && echo mine >"$home/.config/niri/dms"
rj niri -- install
check 'niri install: refuses foreign dms without linking config.kdl' \
    '[[ $code -ne 0 && ! -L $home/.config/niri/config.kdl && $(cat "$home/.config/niri/dms") == mine ]]'
rj niri -- uninstall
check 'niri uninstall: leaves foreign dms alone' \
    '[[ $code -eq 0 && $(cat "$home/.config/niri/dms") == mine ]] && has "skip:"'

# --- shell (config-only) -----------------------------------------------------
fresh debian
rj shell -- install
check 'shell install: links ~/.bash.d, ~/.profile and ~/.bashrc without pkg calls' \
    '[[ $code -eq 0 && $(readlink "$home/.bash.d") == "$REPO/shell/bash.d" && $(readlink "$home/.profile") == "$REPO/shell/profile" && $(readlink "$home/.bashrc") == "$REPO/shell/bashrc" ]] && no_pkg_calls'
rj shell -- health
check 'shell doctor: checks links and syntax, exits 0' \
    '[[ $code -eq 0 ]] && has "syntax check complete" && has "no problems found"'
check 'shell doctor: warns when aliases is not installed' 'has "aliases is missing"'
check 'shell doctor: warns when env is not installed' 'has ".env is missing"'
rj shell -- time
check 'shell time: lists bash.d startup timings' \
    '[[ $code -eq 0 ]] && has "shell startup:" && has "00-env.sh" && has "total"'
out=$(env -i HOME="$home" PATH="$(path_for)" TERM=dumb \
    bash --noprofile --norc -ic 'source "$HOME/.bashrc"' 2>&1)
check 'shell startup: default interactive start reports total only' \
    '[[ $(printf "%s\n" "$out" | grep -c "^shell startup:.*total$") -eq 1 ]] && ! printf "%s\n" "$out" | grep -q "00-env.sh"'
out=$(env -i HOME="$home" PATH="$(path_for)" TERM=dumb BASH_STARTUP_TIMING=0 \
    bash --noprofile --norc -ic 'source "$HOME/.bashrc"' 2>&1)
check 'shell startup: BASH_STARTUP_TIMING=0 disables the report' \
    '[[ $out != *"shell startup:"* ]]'
out=$(env -i HOME="$home" PATH="$(path_for)" TERM=dumb \
    bash --noprofile --norc -ic 'source "$HOME/.profile"' 2>&1)
check 'shell startup: login profile path reports total once' \
    '[[ $(printf "%s\n" "$out" | grep -c "^shell startup:.*total$") -eq 1 ]]'
rj shell -- uninstall
check 'shell uninstall: removes all links' \
    '[[ $code -eq 0 && ! -L $home/.bash.d && ! -L $home/.profile && ! -L $home/.bashrc ]]'
fresh debian
echo mine >"$home/.bashrc"
rj shell -- install
check 'shell install: refuses foreign ~/.bashrc without linking other paths' \
    '[[ $code -ne 0 && ! -L $home/.bash.d && ! -L $home/.profile && $(cat "$home/.bashrc") == mine ]]'
rj shell -- uninstall
check 'shell uninstall: leaves foreign ~/.bashrc alone' \
    '[[ $code -eq 0 && $(cat "$home/.bashrc") == mine ]] && has "skip:"'
fresh debian
echo mine >"$home/.profile"
rj shell -- install
check 'shell install: refuses foreign ~/.profile without linking other paths' \
    '[[ $code -ne 0 && ! -L $home/.bash.d && ! -L $home/.bashrc && $(cat "$home/.profile") == mine ]]'
rj shell -- uninstall
check 'shell uninstall: leaves foreign ~/.profile alone' \
    '[[ $code -eq 0 && $(cat "$home/.profile") == mine ]] && has "skip:"'
fresh debian
echo mine >"$home/.bash.d"
rj shell -- install
check 'shell install: refuses foreign ~/.bash.d' \
    '[[ $code -ne 0 && $(cat "$home/.bash.d") == mine ]]'
cp -R "$REPO/shell/bash.d" "$tmp/old-bash.d"
fresh debian
ln -s "$tmp/old-bash.d" "$home/.bash.d"
rj shell -- install
check 'shell install: relinks identical ~/.bash.d' \
    '[[ $code -eq 0 && $(readlink "$home/.bash.d") == "$REPO/shell/bash.d" ]] && has "relinked: $home/.bash.d -> $REPO/shell/bash.d"'
fresh debian
echo mine >"$home/.profile"
rj_path "$REPO/shell/justfile" DOTFILES_YES=1 -- install
check 'shell install: confirms overwrite and backs up differing ~/.profile' \
    '[[ $code -eq 0 && $(readlink "$home/.profile") == "$REPO/shell/profile" && $(ls "$home"/.profile.*.bak 2>/dev/null | wc -l) -eq 1 ]] && has "changed: backup $home/.profile."'

# --- aliases (config-only) ---------------------------------------------------
fresh debian
rj shell -- install
rj aliases -- install
check 'aliases install: links ~/.aliases without pkg calls' \
    '[[ $code -eq 0 && $(readlink "$home/.aliases") == "$REPO/aliases/aliases.sh" ]] && no_pkg_calls'
rj aliases -- health
check 'aliases doctor: link and syntax ok' \
    '[[ $code -eq 0 ]] && has "links to $REPO/aliases/aliases.sh" && has "syntax ok" && has "no problems found"'
out=$(env -u DOTFILES_HEALTH_VERBOSE HOME="$home" PATH="$(path_for)" \
    "$JUST" --justfile "$REPO/aliases/justfile" health 2>&1)
code=$?
check 'aliases health: quiet by default' \
    '[[ $code -eq 0 && $out == "no problems found" ]]'
rj aliases -- uninstall
check 'aliases uninstall: removes link' '[[ $code -eq 0 && ! -L $home/.aliases ]]'
fresh debian
rj shell -- install
echo mine >"$home/.aliases"
rj aliases -- install
check 'aliases install: refuses foreign ~/.aliases' '[[ $code -ne 0 && $(cat "$home/.aliases") == mine ]]'
rj aliases -- uninstall
check 'aliases uninstall: leaves foreign ~/.aliases alone' \
    '[[ $code -eq 0 && $(cat "$home/.aliases") == mine ]] && has "skip:"'
cp "$REPO/aliases/aliases.sh" "$tmp/old-aliases"
fresh debian
rj shell -- install
ln -s "$tmp/old-aliases" "$home/.aliases"
rj aliases -- install
check 'aliases install: relinks identical ~/.aliases' \
    '[[ $code -eq 0 && $(readlink "$home/.aliases") == "$REPO/aliases/aliases.sh" ]] && has "relinked: $home/.aliases -> $REPO/aliases/aliases.sh"'
fresh debian
rj shell -- install
echo mine >"$home/.aliases"
rj_path "$REPO/aliases/justfile" DOTFILES_YES=1 -- install
check 'aliases install: confirms overwrite and backs up differing ~/.aliases' \
    '[[ $code -eq 0 && $(readlink "$home/.aliases") == "$REPO/aliases/aliases.sh" && $(cat "$(ls "$home"/.aliases.*.bak | head -n1)") == mine ]] && has "changed: backup $home/.aliases."'
fresh debian
rj aliases -- install
check 'aliases install: refuses without shell loader' \
    '[[ $code -ne 0 && ! -L $home/.aliases ]] && has "just install shell"'
rj aliases -- health
check 'aliases health: missing shell loader fails' \
    '[[ $code -ne 0 ]] && has "aliases loader missing"'
fresh debian
rj shell -- install
rj aliases -- install
out=$(env -u DOTFILES_HEALTH_VERBOSE HOME="$home" PATH="$(path_for)" \
    "$JUST" --justfile "$REPO/aliases/justfile" health 2>&1)
code=$?
check 'aliases health: quiet by default gives one positive line' \
    '[[ $code -eq 0 && $out == "no problems found" ]]'
cp -R "$REPO/aliases" "$tmp/aliases-ok"
cp -R "$REPO/aliases" "$tmp/aliases-bad"
fresh debian
rj_path "$tmp/aliases-ok/justfile" VISUAL="$ed_append" EDITOR="$ed_append" -- edit
check 'aliases edit: editor runs and syntax check passes' \
    '[[ $code -eq 0 && $(grep -cx "# edited" "$tmp/aliases-ok/aliases.sh") -eq 1 ]] && has "valid shell syntax"'
rj_path "$tmp/aliases-bad/justfile" VISUAL="$ed_break" EDITOR="$ed_break" -- edit
check 'aliases edit: syntax error fails and keeps the edit' \
    '[[ $code -ne 0 && $(grep -cx "if then" "$tmp/aliases-bad/aliases.sh") -eq 1 ]] && has "syntax error"'

# --- env (template rendered with gopass) -------------------------------------
cp -R "$REPO/env" "$tmp/env-ok"
cp -R "$REPO/env" "$tmp/env-bad"
cp -R "$REPO/env" "$tmp/env-edit-bad"
fresh debian
cp "$fakes/bins/gopass" "$home/bin/gopass"
rj env -- health
check 'env doctor: missing ~/.env fails' \
    '[[ $code -ne 0 ]] && has "fail: $home/.env is missing; run '"'"'just install'"'"'"'
rj env -- install
check 'env install: renders secret placeholders, writes mode 600' \
    '[[ $code -eq 0 && -f $home/.env && $(stat -c "%a" "$home/.env") == 600 ]] && grep -q "ARTIFACTORY_AUTH=secret-thales/artifactory" "$home/.env" && ! grep -q "{{" "$home/.env" && logged "gopass process $REPO/env/env.tmpl"'
rj env -- health
check 'env doctor after install: no problems' \
    '[[ $code -eq 0 ]] && has "ok:   $home/.env permissions are 600" && has "no problems found"'
rj env -- install
check 'env install again: unchanged, no output' \
    '[[ $code -eq 0 && -z $out ]] && ! ls "$home"/.env.*.bak >/dev/null 2>&1'
chmod 644 "$home/.env"
rj env -- health
check 'env doctor: flags insecure ~/.env permissions' \
    '[[ $code -ne 0 ]] && has "permissions are 644"'
chmod 600 "$home/.env"
rj env -- uninstall
check 'env uninstall: removes unchanged rendered ~/.env' \
    '[[ $code -eq 0 && ! -e $home/.env ]] && has "changed: removed $home/.env"'
echo mine >"$home/.env"
rj env -- uninstall
check 'env uninstall: leaves edited ~/.env alone' \
    '[[ $code -eq 0 && $(cat "$home/.env") == mine ]] && has "skip:"'
fresh debian
cp "$fakes/bins/gopass" "$home/bin/gopass"
echo old >"$home/.env"
rj env -- install
check 'env install: backs up a changed ~/.env' \
    '[[ $code -eq 0 ]] && bk=$(ls "$home"/.env.*.bak 2>/dev/null | head -n1) && [[ -n $bk && $(cat "$bk") == old && -f $home/.env && $(stat -c "%a" "$home/.env") == 600 ]] && has "changed: backup $home/.env."'
printf 'BROKEN="unterminated\n' >"$tmp/env-bad/env.tmpl"
fresh debian
cp "$fakes/bins/gopass" "$home/bin/gopass"
echo keep >"$home/.env"
rj_path "$tmp/env-bad/justfile" -- install
check 'env install: invalid rendered output leaves ~/.env untouched' \
    '[[ $code -ne 0 && $(cat "$home/.env") == keep ]] && has "not valid shell"'
fresh debian
rj_path "$tmp/env-ok/justfile" VISUAL=true EDITOR=true -- edit
check 'env edit: valid template passes validation' \
    '[[ $code -eq 0 ]] && has "valid shell syntax"'
rj_path "$tmp/env-edit-bad/justfile" VISUAL="$ed_break" EDITOR="$ed_break" -- edit
check 'env edit: syntax error fails and keeps the edit' \
    '[[ $code -ne 0 && $(grep -cx "if then" "$tmp/env-edit-bad/env.tmpl") -eq 1 ]] && has "syntax error"'

# --- taskdog (pipx) ----------------------------------------------------------
fresh debian
rj taskdog -- packages
check 'taskdog packages: pipx when missing on debian' '[[ $code -eq 0 && $out == pipx ]] && no_pkg_calls'
rj taskdog DOTFILES_YES=1 -- pull
check 'taskdog pull: downloads pipx without installing' \
    '[[ $code -eq 0 ]] && logged "sudo apt-get install -y --download-only pipx" && [[ ! -e $home/bin/pipx ]]'
fresh debian
rj taskdog DOTFILES_YES=1 -- install
check 'taskdog install: installs pipx, taskdog-ui, taskdog-mcp and links cli.toml' \
    '[[ $code -eq 0 && $(readlink "$home/.config/taskdog/cli.toml") == "$REPO/taskdog/cli.toml" && -x $home/bin/taskdog && -x $home/bin/taskdog-mcp ]] && logged "sudo apt-get install -y pipx" && logged "pipx install taskdog-ui" && logged "pipx install taskdog-mcp"'
rj taskdog -- install
check 'taskdog install again: skips already-installed pipx packages' \
    '[[ $code -eq 0 && $(grep -c "^pipx install" "$home/calls.log") -eq 2 ]]'
rj taskdog -- health
check 'taskdog doctor after install: no problems' \
    '[[ $code -eq 0 ]] && has "ok:   pipx" && has "ok:   taskdog " && has "ok:   taskdog-mcp " && has "no problems found"'
rj taskdog -- uninstall
check 'taskdog uninstall: removes link and pipx packages' \
    '[[ $code -eq 0 && ! -L $home/.config/taskdog/cli.toml && ! -e $home/bin/taskdog && ! -e $home/bin/taskdog-mcp ]] && logged "pipx uninstall taskdog-ui" && logged "pipx uninstall taskdog-mcp"'
fresh debian
mkdir -p "$home/.config/taskdog" && echo mine >"$home/.config/taskdog/cli.toml"
rj taskdog -- install
check 'taskdog install: refuses foreign cli.toml before pkg calls' \
    '[[ $code -ne 0 && $(cat "$home/.config/taskdog/cli.toml") == mine ]] && no_pkg_calls'
fresh arch
rj taskdog -- packages
check 'taskdog packages: python-pipx when missing on arch' '[[ $code -eq 0 && $out == python-pipx ]] && no_pkg_calls'
rj taskdog DOTFILES_YES=1 -- install
check 'taskdog arch install: pacman --noconfirm python-pipx' \
    '[[ $code -eq 0 && -x $home/bin/taskdog && -x $home/bin/taskdog-mcp ]] && logged "sudo pacman -S --needed --noconfirm python-pipx"'

# --- edit recipes shared by the remaining components ---------------------------
# Edits run on copies, so repository files stay untouched.
nocheck=$tmp/nocheck
mkdir -p "$nocheck"
for f in "$sys"/*; do
    case ${f##*/} in python3* | git) continue ;; esac
    ln -s "$(readlink "$f")" "$nocheck/${f##*/}"
done
edit_copy() {
    rm -rf "$tmp/edit"
    mkdir -p "$tmp/edit"
    cp -R "$REPO/$1" "$tmp/edit/$1"
    mkdir "$tmp/edit/tools"
    cp "$REPO/tools/edit-files.sh" "$tmp/edit/tools/"
    cp "$REPO/tools/palette.sh" "$tmp/edit/tools/"
    fresh debian
}
edit_checked() { # dir file valid-label error-label needs
    local dir=$1 file=$2 label=$3 error=$4 needs=$5 ssh_bin
    edit_copy "$dir"
    case $needs in
    yaml | tomllib)
        if ! PATH=$sys python3 -c "import $needs" 2>/dev/null; then
            echo "SKIP $dir edit: python3 $needs is unavailable"
            needs=missing
        fi ;;
    ssh)
        if ssh_bin=$(command -v ssh); then
            ln -s "$ssh_bin" "$home/bin/ssh"
        else
            echo "SKIP $dir edit: ssh is unavailable"
            needs=missing
        fi ;;
    esac
    if [[ $needs != missing ]]; then
        rj_path "$tmp/edit/$dir/justfile" VISUAL=true EDITOR=false -- edit
        check "$dir edit: valid config passes" '[[ $code -eq 0 ]] && has "$label"'
        rj_path "$tmp/edit/$dir/justfile" VISUAL="$ed_break" EDITOR=false -- edit
        check "$dir edit: syntax error fails and keeps the edit" \
            '[[ $code -ne 0 ]] && has "$error" && ! has "ok:" && grep -qx "if then" "$tmp/edit/$dir/$file"'
    fi
    [[ $needs == bash ]] && return
    edit_copy "$dir"
    rj_path "$tmp/edit/$dir/justfile" PATH="$home/bin:$nocheck" VISUAL=true EDITOR=false -- edit
    check "$dir edit: missing validator is a note, not a success claim" \
        '[[ $code -eq 0 ]] && has "skipped" && ! has "ok:"'
}
for spec in chroncal:config.toml starship:config taskdog:cli.toml tldr:config.toml; do
    edit_checked "${spec%%:*}" "${spec#*:}" "valid TOML syntax" "TOML syntax error" tomllib
done
for spec in dtop:config.yml gh:config.yml glow:config.yml; do
    edit_checked "${spec%%:*}" "${spec#*:}" "valid YAML syntax" "YAML syntax error" yaml
done
edit_checked dux dankcal/ui-settings.json "valid JSON syntax" "JSON syntax error" json
edit_checked git config.toml "valid git config syntax" "git config syntax error" git
edit_checked ssh config "valid ssh config syntax" "ssh config syntax error" ssh
edit_checked nb cli.nbrc "valid shell syntax" "syntax error" bash
edit_copy herdr
rj_path "$tmp/edit/herdr/justfile" PATH="$home/bin:$nocheck" VISUAL=true EDITOR=false -- edit
check 'herdr edit: missing validator is a note, not a success claim' \
    '[[ $code -eq 0 ]] && has "skipped" && ! has "ok:"'
for spec in bat:config gnupg:gpg-agent.conf gopass:config; do
    dir=${spec%%:*} file=${spec#*:}
    edit_copy "$dir"
    rj_path "$tmp/edit/$dir/justfile" VISUAL="$ed_append" EDITOR=false -- edit
    check "$dir edit: opens the source and reports no validator" \
        '[[ $code -eq 0 ]] && has "no format validation" && grep -qx "# edited" "$tmp/edit/$dir/$file"'
done
# Components with several files. rj_tty types TEXT on a terminal; rj_notty has none.
multi_env() {
    env HOME="$home" XDG_CONFIG_HOME="$home/.config" PATH="$(path_for)" CALLS="$home/calls.log" \
        VISUAL="$visual" EDITOR=false "$@"
}
rj_notty() {
    out=$(multi_env setsid -w "$JUST" --justfile "$tmp/edit/$dir/justfile" "$@" 2>&1 </dev/null)
    code=$?
}
rj_tty() {
    local text=$1; shift
    out=$( (sleep 1; printf '%s\n' "$text"; sleep 1) | multi_env timeout 30 script -qec \
        "$(printf '%q ' "$JUST" --justfile "$tmp/edit/$dir/justfile" "$@")" /dev/null 2>&1 | tr -d '\r'
        exit "${PIPESTATUS[1]}")
    code=$?
}
for spec in shell:bash.d/10-options.sh:shell ghostty:themes/dankcolors:ghostty helix:lang.toml:TOML \
    niri:dms/binds.kdl:niri xdg:dirs:shell yazi:theme.toml:TOML; do
    IFS=: read -r dir file label <<<"$spec"
    edit_copy "$dir"
    visual=false
    rj_notty edit
    check "$dir edit: without a terminal lists its files and opens nothing" '[[ $code -eq 0 ]] && has ") $file"'
    rj_notty edit nope
    check "$dir edit: refuses a file it does not manage" '[[ $code -ne 0 ]] && has "is not one of"'
    # A fake validator that rejects what ed_break writes.
    for tool in niri ghostty; do
        printf '#!/bin/sh\necho "%s $*" >>"$CALLS"\n! grep -rqx "if then" "%s"\n' "$tool" "$tmp/edit/$dir" >"$home/bin/$tool"
        chmod +x "$home/bin/$tool"
    done
    visual=$ed_append
    [[ $label == niri ]] && visual=true
    rj_notty edit "$file"
    check "$dir edit <file>: opens and checks it" '[[ $code -eq 0 ]] && has "$file has valid $label"'
    visual=$ed_break
    rj_notty edit "$file"
    check "$dir edit <file>: an error fails and keeps the edit" \
        '[[ $code -ne 0 ]] && has "(file left as edited)" && ! has "ok:" && grep -qx "if then" "$tmp/edit/$dir/$file"'
done
dir=omp visual=false
edit_copy omp
rj_notty edit
check 'omp edit: without a terminal lists both files and opens nothing' \
    '[[ $code -eq 0 ]] && has ") config.yml" && has ") models.yml"'
rj_notty edit nope
check 'omp edit: refuses a file it does not manage' '[[ $code -ne 0 ]] && has "is not one of"'
if PATH=$sys python3 -c 'import yaml' 2>/dev/null; then
    visual=$ed_append
    rj_notty edit config.yml
    check 'omp edit config.yml: opens and checks it' \
        '[[ $code -eq 0 ]] && has "config.yml has valid YAML syntax" && grep -qx "# edited" "$tmp/edit/omp/config.yml"'
    visual=$ed_break
    rj_notty edit models.yml
    check 'omp edit models.yml: an error fails and keeps the edit' \
        '[[ $code -ne 0 ]] && has "(file left as edited)" && ! has "ok:" && grep -qx "if then" "$tmp/edit/omp/models.yml"'
else
    echo "SKIP omp edit: python3 yaml is unavailable"
fi
dir=omp
edit_copy omp
rj_path "$tmp/edit/omp/justfile" PATH="$home/bin:$nocheck" VISUAL=true EDITOR=false -- edit config.yml
check 'omp edit: missing validator is a note, not a success claim' \
    '[[ $code -eq 0 ]] && has "skipped YAML validation" && ! has "ok:"'
dir=helix visual=$ed_append
edit_copy helix
rj_tty 2 edit
check 'picker: a number opens that file only' \
    '[[ $code -eq 0 ]] && grep -qx "# edited" "$tmp/edit/helix/lang.toml" && ! grep -qx "# edited" "$tmp/edit/helix/config.toml"'
rj_tty config.toml edit
check 'picker: a name works too' '[[ $code -eq 0 ]] && grep -qx "# edited" "$tmp/edit/helix/config.toml"'
visual=$ed_break
rj_tty '' edit
check 'picker: an empty answer opens nothing' '[[ $code -ne 0 ]] && has "Nothing changed." && ! grep -rqx "if then" "$tmp/edit/helix"'
rj_tty 9 edit
check 'picker: a number out of range is refused' '[[ $code -ne 0 ]] && has "is not one of" && ! grep -rqx "if then" "$tmp/edit/helix"'
dir=niri visual=true
edit_copy niri
rj_notty edit config.kdl
check 'a missing validator is a note, not a success claim' '[[ $code -eq 0 ]] && has "niri unavailable; skipped" && ! has "ok:"'

# --- apt (repositories through the published installer) -----------------------
cat >"$tmp/apt-installer" <<'EOS'
#!/bin/sh
echo "installer ran" >>"$CALLS"
mkdir -p "$DOTFILES_ETC/apt/sources.list.d" "$DOTFILES_ETC/apt/keyrings"
printf 'URIs: https://apt.alj.cx\nSigned-By: /etc/apt/keyrings/pkg-archive.asc\n' >"$DOTFILES_ETC/apt/sources.list.d/pkg.sources"
echo key >"$DOTFILES_ETC/apt/keyrings/pkg-archive.asc"
EOS
echo '<html>error page</html>' >"$tmp/apt-error-page"
fresh_apt() { # os-id version
    fresh debian
    aptetc=$home/etc
    mkdir -p "$aptetc"
    printf 'ID=%s\nVERSION_ID=%s\n' "$1" "$2" >"$aptetc/os-release"
    printf '#!/bin/sh\necho amd64\n' >"$home/bin/dpkg"
    cat >"$home/bin/curl" <<'EOS'
#!/bin/sh
echo "curl" >>"$CALLS"
while [ "$1" != --output ]; do shift; done
cp "$CURL_BODY" "$2"
EOS
    chmod +x "$home/bin/dpkg" "$home/bin/curl"
}
rj_apt() { rj apt XDG_CACHE_HOME="$home/.cache" XDG_RUNTIME_DIR="$home" DOTFILES_ETC="$aptetc" CURL_BODY="${body:-$tmp/apt-installer}" -- "$@"; }
aptscript=.cache/dotfiles/apt/install.sh
fresh_apt debian 13
rj_apt packages
check 'apt packages: lists the repositories step when missing' '[[ $code -eq 0 && $out == apt-repositories ]]'
rj_apt install
check 'apt install: needs a pulled installer' '[[ $code -ne 0 ]] && has "just pull apt" && ! logged "installer ran"'
rj_apt health
check 'apt doctor: fails when not configured' '[[ $code -ne 0 ]] && has "not configured"'
body=$tmp/apt-error-page rj_apt pull
check 'apt pull: rejects an error page and keeps nothing' \
    '[[ $code -ne 0 && -z $(ls "$home/.cache/dotfiles/apt") ]] && has "did not return a shell script"'
rj_apt pull
check 'apt pull: keeps the installer without running it' \
    '[[ $code -eq 0 ]] && cmp -s "$tmp/apt-installer" "$home/$aptscript" && has "sha256" && ! logged "installer ran"'
rj_apt install
check 'apt install: runs the pulled installer' '[[ $code -eq 0 ]] && logged "installer ran"'
rj_apt install
check 'apt install again: skips a configured host' \
    '[[ $code -eq 0 && $(grep -c "installer ran" "$home/calls.log") -eq 1 ]]'
rj_apt packages
check 'apt packages: empty once configured' '[[ $code -eq 0 && -z $out ]]'
rj_apt health
check 'apt doctor after install: no problems' '[[ $code -eq 0 ]] && has "no problems found"'
rj_apt uninstall
check 'apt uninstall: leaves the repositories alone' \
    '[[ $code -eq 0 && -f $aptetc/apt/sources.list.d/pkg.sources ]] && has "not implemented"'
printf 'URIs: https://example.org\nSigned-By: /etc/apt/keyrings/gone.asc\n' >"$aptetc/apt/sources.list.d/other.sources"
rj_apt health
check 'apt doctor: flags a missing signing key' '[[ $code -ne 0 ]] && has "fail: other.sources: signing key /etc/apt/keyrings/gone.asc"'
for os_id in "arch rolling" "debian 12"; do
    fresh_apt $os_id
    rj_apt packages
    check "apt packages: empty on $os_id" '[[ $code -eq 0 && -z $out ]]'
    rj_apt pull; c1=$code
    rj_apt install; c2=$code
    rj_apt health
    check "apt: pull, install and doctor skip $os_id" \
        '[[ $c1$c2$code == 000 && ! -s $home/calls.log ]] && has "skip:"'
done

# --- hostdr (clone in /opt) --------------------------------------------------
upstream=$tmp/host-doctor-upstream
git_up() { git -C "$upstream" -c user.name=t -c user.email=t@example.org "$@" >/dev/null 2>&1; }
mkdir "$upstream"
git_up init
printf '#!/bin/sh\necho one\n' >"$upstream/hostdr"
chmod +x "$upstream/hostdr"
git_up add hostdr
git_up commit -m one
rj_hostdr() { rj hostdr DOTFILES_OPT="$home/opt" DOTFILES_HOSTDR_URL="$upstream" -- "$@"; }
fresh debian
mkdir "$home/opt"
rj_hostdr packages
check 'hostdr packages: listed until cloned' '[[ $code -eq 0 && $out == host-doctor ]]'
rj_hostdr install
check 'hostdr install: needs the clone' '[[ $code -ne 0 && ! -L $home/.local/bin/hostdr ]] && has "just pull hostdr"'
rj_hostdr pull
check 'hostdr pull: clones without sudo into a writable parent' \
    '[[ $code -eq 0 && -x $home/opt/host-doctor/hostdr && ! -s $home/calls.log ]]'
rj_hostdr packages
check 'hostdr packages: empty once cloned' '[[ $code -eq 0 && -z $out ]]'
rj_hostdr install
check 'hostdr install: links into ~/.local/bin' \
    '[[ $code -eq 0 && $(readlink "$home/.local/bin/hostdr") == "$home/opt/host-doctor/hostdr" ]]'
rj_hostdr health
check 'hostdr doctor after install: no problems' '[[ $code -eq 0 ]] && has "no problems found"'
printf '#!/bin/sh\necho two\n' >"$upstream/hostdr"
git_up commit -am two
rj_hostdr pull
check 'hostdr pull again: updates the clone' '[[ $code -eq 0 && $("$home/.local/bin/hostdr") == two ]]'
git -C "$home/opt/host-doctor" remote set-url origin https://example.org/other
rj_hostdr pull
check 'hostdr pull: refuses a clone of something else' '[[ $code -ne 0 ]] && has "refusing to update"'
rj_hostdr uninstall
check 'hostdr uninstall: removes the link, keeps the clone' \
    '[[ $code -eq 0 && ! -L $home/.local/bin/hostdr && -d $home/opt/host-doctor/.git ]] && has "skip:"'
fresh debian
mkdir -p "$home/opt/host-doctor" "$home/.local/bin"
echo mine >"$home/opt/host-doctor/file"
rj_hostdr pull
check 'hostdr pull: refuses a foreign directory' '[[ $code -ne 0 && $(cat "$home/opt/host-doctor/file") == mine ]]'
rm -r "$home/opt/host-doctor"
rj_hostdr pull
echo mine >"$home/.local/bin/hostdr"
rj_hostdr install
check 'hostdr install: refuses a foreign hostdr' '[[ $code -ne 0 && $(cat "$home/.local/bin/hostdr") == mine ]]'
if [[ $(id -u) -ne 0 ]]; then
    fresh debian
    mkdir "$home/opt"
    chmod 555 "$home/opt"
    rj_hostdr pull
    check 'hostdr pull: creates the directory through sudo, owned by the user' \
        'logged "sudo install -d -m 0755 -o $(id -u) -g $(id -g) -- $home/opt/host-doctor"'
    chmod 755 "$home/opt"
fi

# --- hosts (managed lines in a copy of /etc/hosts) ---------------------------
hosts_dir=$tmp/hosts-component
cp -R "$REPO/hosts" "$hosts_dir"
printf 'charm firelink\nnats firelink # comment\nwiki localhost\n' >"$hosts_dir/services"
fresh_hosts() {
    fresh debian
    printf '127.0.0.1\tlocalhost\n10.0.0.9\tother other-alias # mine\n' >"$home/hosts"
    cp "$home/hosts" "$home/hosts.orig"
    echo 100.64.0.1 >"$home/firelink"
    cat >"$home/bin/getent" <<'EOS'
#!/bin/sh
case $2 in
localhost) echo "127.0.0.1 STREAM localhost" ;;
firelink) [ -s "$HOME/firelink" ] || exit 2; echo "$(cat "$HOME/firelink") STREAM firelink" ;;
*) exit 2 ;;
esac
EOS
    chmod +x "$home/bin/getent"
}
rj_hosts() { rj_path "$hosts_dir/justfile" DOTFILES_HOSTS_FILE="$home/hosts" "${vars_hosts[@]}" -- "$@"; }
vars_hosts=(VISUAL=true)
host_line() { grep -qxF -- "$1"$'\t'"$2"$'\t# env:service' "$home/hosts"; }
fresh_hosts
rj_hosts packages
check 'hosts packages: pending before install, file untouched' \
    '[[ $code -eq 0 && $out == hosts-entries ]] && cmp -s "$home/hosts" "$home/hosts.orig"'
rj_hosts health
check 'hosts doctor: fails before install' '[[ $code -ne 0 ]] && has "fail: charm"'
rj_hosts install
check 'hosts install: adds the services and keeps other lines' \
    '[[ $code -eq 0 && $(head -n2 "$home/hosts") == "$(cat "$home/hosts.orig")" ]] && host_line 100.64.0.1 charm && host_line 100.64.0.1 nats && host_line 127.0.0.1 wiki'
check 'hosts install: backs up the previous file' 'cmp -s "$home/hosts.orig" "$home/.local/state/dotfiles/hosts/hosts.bak"'
: >"$home/calls.log"
rj_hosts install
check 'hosts install again: no change, no output' '[[ $code -eq 0 && ! -s $home/calls.log && -z $out ]]'
rj_hosts packages
check 'hosts packages: empty once installed' '[[ $code -eq 0 && -z $out ]]'
rj_hosts health
check 'hosts doctor after install: no problems' '[[ $code -eq 0 ]] && has "no problems found"'
echo 100.64.0.2 >"$home/firelink"
rj_hosts health
check 'hosts doctor: reports a changed address' '[[ $code -ne 0 ]] && has "fail: charm is 100.64.0.1, but firelink is 100.64.0.2"'
rj_hosts install
check 'hosts install: replaces a changed address' \
    '[[ $code -eq 0 ]] && host_line 100.64.0.2 charm && ! grep -q 100.64.0.1 "$home/hosts"'
: >"$home/firelink"
rj_hosts install
check 'hosts install: an unresolved target warns and keeps its line' \
    '[[ $code -eq 0 ]] && has "warn: charm: cannot resolve firelink" && host_line 100.64.0.2 charm'
rj_hosts uninstall
check 'hosts uninstall: restores the other lines exactly' '[[ $code -eq 0 ]] && cmp -s "$home/hosts" "$home/hosts.orig"'
fresh_hosts
printf '10.1.1.1\tCharm\n' >>"$home/hosts"
cp "$home/hosts" "$home/hosts.orig"
rj_hosts install
check 'hosts install: refuses a conflicting unmanaged line' \
    '[[ $code -ne 0 && ! -s $home/calls.log ]] && has "says 10.1.1.1" && cmp -s "$home/hosts" "$home/hosts.orig"'
fresh_hosts
printf '100.64.0.1\tcharm\n' >>"$home/hosts"
rj_hosts install
check 'hosts install: accepts a matching unmanaged line without a duplicate' \
    '[[ $code -eq 0 && $(grep -c charm "$home/hosts") -eq 1 ]]'
rj_hosts edit
check 'hosts edit: valid file passes' '[[ $code -eq 0 ]] && has "valid syntax"'
vars_hosts=(VISUAL="$ed_break")
printf 'one two three\n' >>"$hosts_dir/services"
rj_hosts edit
check 'hosts edit: invalid line fails' '[[ $code -ne 0 ]] && has "expected SERVICE TARGET"'

# --- gopass sync -------------------------------------------------------------
fresh debian
rj gopass -- sync
check 'gopass sync: skipped when gopass is missing' '[[ $code -eq 0 ]] && has "skip: gopass is not installed"'
cat >"$home/bin/gopass" <<'EOS'
#!/bin/sh
if [ "$1 $2" = "config mounts.path" ]; then echo "$HOME/vault"; exit 0; fi
echo "gopass $*" >>"$CALLS"
exit "${GOPASS_EXIT:-0}"
EOS
chmod +x "$home/bin/gopass"
rj gopass -- sync
check 'gopass sync: skipped without a store' '[[ $code -eq 0 ]] && has "skip: no password store" && ! logged "gopass sync"'
mkdir "$home/vault"
rj gopass -- sync
check 'gopass sync: syncs an existing store' '[[ $code -eq 0 ]] && logged "gopass sync"'
rj gopass GOPASS_EXIT=5 -- sync
check 'gopass sync: a failure is reported' '[[ $code -ne 0 ]]'

exit $status
