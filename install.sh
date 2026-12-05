#!/usr/bin/env bash
#
# An 8bit walkthrough: takes a person through a procedure, one screen per
# stage. Based on Matt Pocock's wizard template (MIT):
# https://github.com/mattpocock/skills/tree/main/skills/engineering/wizard
#
# Everything above the "STEPS" marker is the walkthrough library, a verbatim
# copy of docs/agents/walkthrough/base.sh in the 8bit-industries/skills
# repository. Never edit it in a walkthrough: change it in skills, then copy
# it again into every walkthrough. Fetch the current one with:
#   gh api repos/8bit-industries/skills/contents/docs/agents/walkthrough/base.sh -H "Accept: application/vnd.github.raw"
# The script's own settings and stages go below the marker.

set -euo pipefail

# bash 4.4 or newer: before it, set -u treats an empty array as unset, and
# macOS's /bin/bash is 3.2. On a Mac, install a newer bash with Homebrew.
if (( BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 4) )); then
  printf '✗ this needs bash 4.4 or newer, not %s: on macOS, brew install bash\n' "$BASH_VERSION" >&2
  exit 1
fi

# A UTF-8 locale, so ${#…} counts characters, not bytes, and the box and the
# lists measure emoji right. C.UTF-8 where the locale has none.
case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in
  *UTF-8* | *utf8* | *UTF8* | *utf-8*) ;;
  *) export LC_ALL=C.UTF-8 ;;
esac

# ── settings (each script sets these below the marker) ────────────────────
# Plain defaults, never read from the environment: an exported YES or
# ENV_FILE must not answer questions or pick the file values go to.
NAME="WALKTHROUGH"           # the box's title, in capitals: CLAUDE-RC INSTALLER
EMOJI="🧭"                    # before the title, and in --help
STAGES=()                     # "emoji|Title" for each stage this run shows
SCRIPT="install.sh"            # its file name, for --help
USAGE_ARGS=""                 # its arguments, for --help's first line: d|s|p
USAGE=""                      # what --help prints after the common flags
ENV_FILE="/dev/null"              # where ask and write_env keep values

# ── colours and messages ──────────────────────────────────────────────────
# Empty when the output is not a terminal, so logs stay plain.
if [[ -t 1 ]] && command -v tput >/dev/null 2>&1 && (( $(tput colors 2>/dev/null || echo 0) >= 8 )); then
  BOLD=$(tput bold) DIM=$(tput dim) RESET=$(tput sgr0)
  GREEN=$(tput setaf 2)
  # A warning in bold amber (bold yellow without 256 colours), an error in
  # bold red.
  if (( "$(tput colors)" >= 256 )); then
    AMBER="$BOLD$(tput setaf 214)"
  else
    AMBER="$BOLD$(tput setaf 3)"
  fi
  ERROR=$BOLD$(tput setaf 1)
else
  BOLD="" DIM="" RESET="" GREEN="" AMBER="" ERROR=""
fi

step()  { printf '  %s•%s %s\n' "$DIM" "$RESET" "$1"; }
note()  { printf '  %s%s%s\n' "$DIM" "$1" "$RESET"; }
# notice: something to know that needs nothing now, in plain text.
notice() { printf '  %sℹ%s %s\n' "$BOLD" "$RESET" "$1"; }
done_() { printf '  %s✓%s %s%s%s %s\n' "$BOLD$GREEN" "$RESET" "$GREEN" "$1" "$RESET" "${2:-}"; }
warn()  { printf '  %s! %s%s\n' "$AMBER" "$1" "$RESET"; }
# error goes to stderr, so it is in colour only when stderr is a terminal too.
error() { local c=""; if [[ -t 2 ]]; then c=$ERROR; fi; printf '  %s✗ %s%s\n' "$c" "$1" "${c:+$RESET}" >&2; }
tilde() { printf '%s' "${1/#$HOME/\~}"; }

# heading TEXT: a section of a screen, such as 🧭 Contents, in bold.
heading() { printf '\n  %s%s%s\n' "$BOLD" "$1" "$RESET"; }

# ── the 8bit box ──────────────────────────────────────────────────────────
# box, width_of, tool_start and tool_end are copied from 8bit-industries/actions,
# .github/scripts/box.sh, the box of every 8bit action's log: change them
# there and copy them again.
# width_of's emoji rules and emoji are here first: box.sh in actions gets
# the same change, and this copy then matches it again.

# box <line> <line> <line> [<line> ...]: the box, sized to its longest line,
# the logo on the left and vertically centred beside the lines, after a
# blank line that sets it apart from what came before.
#
# The logo is five pixel rows of five, drawn two pixel rows to a line of
# text with half blocks (▀ ▄ █), so it can sit half a line lower: centred
# to within half a pixel whatever the number of lines. Three lines draw it
# at the top, as  █▀█ / ██▀██ / ▀▀▀▀▀.
box() {
  local pixels=(01110 01010 11111 11011 11111)
  local rows=$(($# > 3 ? $# : 3)) width=0 line rule i pad len mark
  local offset top bottom x t b
  for line in "$@"; do
    len=$(width_of "$line")
    if [ "$len" -gt "$width" ]; then width=$len; fi
  done
  # Blank pixel rows above the logo: half of what the lines leave over.
  offset=$(((rows * 2 - ${#pixels[@]}) / 2))
  printf -v rule '%*s' $((width + 11)) ''
  printf '\n╭%s╮\n' "${rule// /─}"
  for ((i = 0; i < rows; i++)); do
    top=$((i * 2 - offset)) bottom=$((i * 2 + 1 - offset)) mark=""
    for ((x = 0; x < 5; x++)); do
      t=0 b=0
      if [ "$top" -ge 0 ] && [ "$top" -lt "${#pixels[@]}" ]; then t=${pixels[top]:x:1}; fi
      if [ "$bottom" -ge 0 ] && [ "$bottom" -lt "${#pixels[@]}" ]; then b=${pixels[bottom]:x:1}; fi
      case "$t$b" in
        11) mark+="█" ;;
        10) mark+="▀" ;;
        01) mark+="▄" ;;
        *) mark+=" " ;;
      esac
    done
    line="${*:i+1:1}"
    len=$(width_of "$line")
    pad=$((width - len))
    # The cursor move only where the terminal reads escape codes (not
    # TERM=dumb), and the box fits it: on a narrower one its lines wrap, and
    # a border moved to its column would land on the wrapped row.
    if [ -t 1 ] && [ "${TERM:-dumb}" != dumb ] && { [ -z "${_box_cols:-}" ] || [ "$((width + 13))" -le "$_box_cols" ]; }; then
      # On a terminal the right border goes to its column by a cursor move
      # (CSI G), so it stays straight where the terminal draws an emoji
      # narrower or wider than width_of counts it. CSI K then clears the
      # rest of the row, so nothing left on the screen shows beside it.
      printf '│  %s  %s%*s  \e[%dG│\e[K\n' "$mark" "$line" "$pad" '' $((width + 13))
    else
      printf '│  %s  %s%*s  │\n' "$mark" "$line" "$pad" ''
    fi
  done
  printf '╰%s╯\n' "${rule// /─}"
}

# _WIDE: the characters below U+1F000 a terminal always draws as an emoji,
# two columns wide (Unicode's Emoji_Presentation), such as ✅ ❌ ⭐ ⌛.
_WIDE="⌚⌛⏩⏪⏫⏬⏰⏳◽◾☔☕♈♉♊♋♌♍♎♏♐♑♒♓♿⚓⚡⚪⚫⚽⚾⛄⛅⛎⛔⛪⛲⛳⛵⛺⛽✅✊✋✨❌❎❓❔❕❗➕➖➗➰➿⬛⬜⭐⭕"
# _TEXT: the characters from U+1F000 a terminal draws as text unless a
# variation selector follows (🕹️ 🛡️ 🗂️); any other from there is always an emoji.
_TEXT="🅰🅱🅾🅿🈂🈷🌡🌤🌥🌦🌧🌨🌩🌪🌫🌬🌶🍽🎖🎗🎙🎚🎛🎞🎟🏋🏌🏍🏎🏔🏕🏖🏗🏘🏙🏚🏛🏜🏝🏞🏟🏳🏵🏷🐿👁📽🕉🕊🕯🕰🕳🕴🕵🕶🕷🕸🕹🖇🖊🖋🖌🖍🖐🖥🖨🖱🖲🖼🗂🗃🗄🗑🗒🗓🗜🗝🗞🗡🗣🗨🗯🗳🗺🛋🛍🛎🛏🛠🛡🛢🛣🛤🛥🛩🛰🛳"

# width_of <text>: how many columns the text takes in a terminal. An emoji
# (U+1F000 and up, or one of _WIDE) takes two; a character a variation
# selector draws as an emoji (⏲️ ⚙️ 🕹️) takes one, as some terminals draw it
# one column wide and others two: emoji pads it to two either way. A
# zero-width joiner takes none, anything else one.
width_of() {
  local text=$1 i c code n=0 last=0
  for ((i = 0; i < ${#text}; i++)); do
    c=${text:i:1}
    printf -v code '%d' "'$c"
    if [ "$code" -eq 65039 ]; then
      # After one of _TEXT, the selector marks a text character: one
      # column, like the others.
      if [ "$last" -eq 2 ]; then n=$((n - 1)); fi
      last=0
    elif [ "$code" -eq 8205 ]; then
      last=0
    elif [ "$code" -ge 126976 ]; then
      n=$((n + 2)) last=3
      if [[ $_TEXT == *"$c"* ]]; then last=2; fi
    elif [ "$code" -ge 8986 ] && [[ $_WIDE == *"$c"* ]]; then
      # From U+231A (⌚) only: below it, and in a C locale where c is one
      # byte, nothing is one of _WIDE.
      n=$((n + 2)) last=3
    else
      n=$((n + 1)) last=1
    fi
  done
  printf '%s' "$n"
}

# emoji "⏲️": the emoji, two columns wide in every terminal. One drawn with a
# variation selector, or any other text character, gets a space after it, so
# the text after it lines up whichever width the terminal draws it.
emoji() {
  if [ "$(width_of "$1")" -ge 2 ]; then printf '%s' "$1"; else printf '%s ' "$1"; fi
}

# tool_start <tool>: a line opening the tool's own output, after a blank
# line, as `── <tool> ───…`; tool_end: the line closing it. Both are as wide
# as rule_width, so the two frame what the tool printed. They fit a narrower
# terminal, so they don't wrap: its width from BOX_COLS (run-action.sh sets
# it, as a step's output is piped), else from tput when the output is the
# terminal. Never from /dev/tty: a background process that touches the
# terminal is stopped. In CI they stay 72.
rule_width=72
_box_cols=${BOX_COLS:-}
if [ -z "$_box_cols" ] && [ -t 1 ]; then _box_cols=$(tput cols 2>/dev/null || true); fi
# A whole number of up to four digits, read in base 10 (08 is no octal).
case "$_box_cols" in
  '' | *[!0-9]* | ?????*) _box_cols="" ;;
  *)
    _box_cols=$((10#$_box_cols))
    if [ "$((_box_cols - 2))" -lt "$rule_width" ]; then rule_width=$((_box_cols - 2)); fi
    if [ "$rule_width" -lt 20 ]; then rule_width=20; fi
    ;;
esac
tool_start() {
  local text="── $1 " rule width pad
  width=$(width_of "$text")
  # A title wider than the line gets no rule after it, rather than a wider one.
  pad=$((rule_width - width))
  if [ "$pad" -lt 0 ]; then pad=0; fi
  printf -v rule '%*s' "$pad" ''
  printf '\n%s%s\n' "$text" "${rule// /─}"
}
tool_end() {
  local rule
  printf -v rule '%*s' "$rule_width" ''
  printf '%s\n' "${rule// /─}"
}

# A walkthrough's lines stop at 40 columns, not the 72 of an action's log: a
# line already printed can't follow a terminal made narrower, so one that
# never reaches its edge never wraps.
if [ "$rule_width" -gt 40 ]; then rule_width=40; fi

# ── questions ─────────────────────────────────────────────────────────────
# Every question a walkthrough asks, in one look: a ? in bold 8bit purple. A
# script that is not a walkthrough may copy this section alone, from here to
# the end marker; it needs BOLD, DIM, RESET, GREEN, note, error and
# width_of.
#
# With --yes (YES=1) nothing waits: each question shows what it took.
#   confirm  no          want         yes
#   ask      the current value, or fails without one
#   choose_one  the first item       choose_many  the items ticked at start
YES=0 # set by --yes only, never from the environment
# A question in bold 8bit purple: the brand's Primary #AE97F7 where the
# terminal shows true colour, else the nearest of 256 (141), else magenta.
QUESTION=""
if [[ -n $RESET ]]; then
  case "${COLORTERM:-}" in
    truecolor | 24bit) QUESTION=$BOLD$'\e[38;2;174;151;247m' ;;
    *) if (( $(tput colors 2>/dev/null || echo 0) >= 256 )); then QUESTION=$BOLD$(tput setaf 141); else QUESTION=$BOLD$(tput setaf 5); fi ;;
  esac
fi

# _existing KEY: KEY's value in ENV_FILE, if any, with write_env's single
# quotes or a plain dotenv double-quoted value undone.
_existing() {
  [[ -f "${ENV_FILE:-}" ]] || return 1
  local line value sq="'\\''"; line=$(grep -E "^${1}=" "$ENV_FILE" | tail -n1) || return 1
  value="${line#*=}"
  if [[ "$value" == \'*\' ]]; then value="${value:1:${#value}-2}"; value="${value//"$sq"/\'}"
  elif [[ "$value" == \"*\" ]]; then
    value="${value:1:${#value}-2}"
    [[ "$value" == *[\\\$\"]* ]] && return 1   # escapes, $ or ": can't decode safely; ask again
  fi
  printf '%s' "$value"
}

# _took "question" "answer": a question --yes answered, and how.
_took() { printf '  %s? %s%s %s%s (--yes)%s\n' "$QUESTION" "$1" "$RESET" "$DIM" "$2" "$RESET"; }

# confirm "question": yes or no, Enter means no. Succeeds on yes.
confirm() {
  local reply=""
  if (( YES )); then _took "$1 [y/N]" no; return 1; fi
  printf '  %s? %s [y/N]%s ' "$QUESTION" "$1" "$RESET"
  read -r reply || true
  [[ "$reply" =~ ^[Yy] ]]
}

# want "question": yes or no, Enter means yes. Succeeds on yes.
want() {
  local reply=""
  if (( YES )); then _took "$1 [Y/n]" yes; return 0; fi
  printf '  %s? %s [Y/n]%s ' "$QUESTION" "$1" "$RESET"
  read -r reply || true
  [[ ! "$reply" =~ ^[Nn] ]]
}

# ask KEY "question": a line of text into $KEY, edited with Readline. The
# value already in ENV_FILE is the default: Enter keeps it.
ask() {
  local key="$1" prompt="$2" current input s=$'\001' e=$'\002' p rc=0
  current=$(_existing "$key" || true)
  if (( YES )); then
    if [[ -z "$current" ]]; then error "${prompt%:}: none saved yet; run it without --yes"; return 1; fi
    _took "$prompt" "$current"; printf -v "$key" '%s' "$current"; return 0
  fi
  # Readline needs the colour codes wrapped in \001..\002 to place the cursor.
  p="  $s$QUESTION$e? $prompt$s$RESET$e "
  [[ -n "$current" ]] && p+="$s$DIM${e}[Enter keeps current]$s$RESET$e "
  read -e -r -p "$p" input || rc=1
  if (( rc )) && [[ -z "$input" ]]; then return 1; fi
  [[ -z "$input" && -n "$current" ]] && input="$current"
  printf -v "$key" '%s' "$input"
}

# ask_secret KEY "question": as ask, but nothing shows as it is typed.
ask_secret() {
  local key="$1" prompt="$2" current input rc=0
  current=$(_existing "$key" || true)
  if (( YES )); then
    if [[ -z "$current" ]]; then error "${prompt%:}: none saved yet; run it without --yes"; return 1; fi
    _took "$prompt" "kept"; printf -v "$key" '%s' "$current"; return 0
  fi
  printf '  %s? %s%s ' "$QUESTION" "$prompt" "$RESET"
  [[ -n "$current" ]] && printf '%s[Enter keeps current]%s ' "$DIM" "$RESET"
  read -rs input || rc=1
  printf '\n'
  if (( rc )) && [[ -z "$input" ]]; then return 1; fi
  [[ -z "$input" && -n "$current" ]] && input="$current"
  printf -v "$key" '%s' "$input"
}

# The lists: drawn in place, read from the keyboard. ↑↓ (or k j) move, space
# ticks, a ticks all or none, Enter goes on, q cancels.
PICKED=()     # choose_many: the ticked labels, in list order
LEFT_OUT=()   # choose_many: the others
PICKED_ONE="" # choose_one: the label picked
_LIST_ENDED=0 # a list just ended, with its blank line: done_stage adds none

# A list hides the cursor and turns off line wrap: both come back however
# the script ends.
# A script that sets an EXIT trap of its own calls _restore from it.
_restore() { if [[ -t 1 ]]; then printf '\e[?25h\e[?7h'; fi; }
trap _restore EXIT
trap 'exit 130' INT

# _list many|one "question" "label|description[|off]" ...: draws the list and
# reads keys until Enter. With many, an item ending in |off starts unticked.
# Fails when q cancels it.
_list() {
  local mode="$1" question="$2" item i n cur=0 key rest width=0 hint all mark tick cols room desc rest_
  shift 2
  local labels=() descs=() ticks=()
  for item in "$@"; do
    labels+=("${item%%|*}")
    rest_=${item#*|}; [[ "$item" == *"|"* ]] || rest_=""
    if [[ "$rest_" == *"|off" ]]; then descs+=("${rest_%|off}"); ticks+=(0); else descs+=("$rest_"); ticks+=(1); fi
    if (( ${#labels[-1]} > width )); then width=${#labels[-1]}; fi
  done
  n=${#labels[@]}
  if (( n == 0 )); then note "nothing to pick from"; return 1; fi
  hint="↑↓ move · enter pick · q cancel"
  [[ $mode == many ]] && hint="↑↓ move · space tick · a all · enter ok · q cancel"
  printf '  %s? %s%s   %s%s%s\n\n' "$QUESTION" "$question" "$RESET" "$DIM" "$hint" "$RESET"
  # A line wider than the terminal would wrap and take two rows, and the
  # redraw, n rows up, would then start too low: cut each description to
  # fit, and turn off wrapping while the list is up.
  cols=$(tput cols 2>/dev/null || echo 80)
  room=$(( cols - width - 11 ))
  [[ -t 1 ]] && printf '\e[?25l\e[?7l'
  # --yes draws the list once, as it starts, and takes it: Enter.
  if (( YES )); then key=""; else key=x; fi
  local drawn=0
  while :; do
    # Off a terminal the list is drawn once, and the pick shown at the end:
    # a redraw moves the cursor up, which a log can't.
    if (( drawn )) && [[ ! -t 1 ]]; then :; else
    for ((i = 0; i < n; i++)); do
      desc=${descs[i]}
      # Cut by the columns it takes, not its characters: an emoji is two.
      if (( $(width_of "$desc") > room )); then
        while [[ -n "$desc" ]] && (( $(width_of "$desc") > room - 1 )); do desc=${desc%?}; done
        if (( room > 1 )); then desc="$desc…"; else desc=""; fi
      fi
      mark="  " tick=""
      if (( i == cur )); then mark="$QUESTION❯$RESET "; fi
      if [[ $mode == many ]]; then
        if (( ticks[i] )); then tick="${GREEN}[x]${RESET} "; else tick="[ ] "; fi
      fi
      [[ -t 1 ]] && printf '\e[2K'
      printf '  %s%s%-*s  %s%s%s\n' "$mark" "$tick" "$width" "${labels[i]}" "$DIM" "$desc" "$RESET"
    done
    fi
    drawn=1
    if [[ -z "$key" ]]; then break; fi
    IFS= read -rsn1 key || key=""
    if [[ $key == $'\e' ]]; then
      IFS= read -rsn2 -t 0.05 rest || rest=""
      key+=$rest
    fi
    case "$key" in
      $'\e[A' | k) cur=$(((cur - 1 + n) % n)) ;;
      $'\e[B' | j) cur=$(((cur + 1) % n)) ;;
      ' ') if [[ $mode == many ]]; then ticks[cur]=$((1 - ticks[cur])); fi ;;
      a | A)
        if [[ $mode == many ]]; then
          all=1
          for ((i = 0; i < n; i++)); do (( ticks[i] )) || all=0; done
          for ((i = 0; i < n; i++)); do ticks[i]=$((1 - all)); done
        fi
        ;;
      q | Q)
        [[ -t 1 ]] && printf '\e[?25h\e[?7h'
        printf '\n'
        note "cancelled"
        return 1
        ;;
      '') break ;;
    esac
    if [[ -t 1 ]]; then printf '\e[%dA' "$n"; fi
  done
  if [[ -t 1 ]]; then printf '\e[?25h\e[?7h'
  elif (( ! YES )); then printf '  %s❯%s %s\n' "$QUESTION" "$RESET" "${labels[cur]}"; fi
  # A blank line ends the list, as one follows its question.
  printf '\n'
  # shellcheck disable=SC2034  # read by done_stage, in the flow section
  _LIST_ENDED=1
  # shellcheck disable=SC2034  # read by the script, below the marker
  PICKED=() LEFT_OUT=() PICKED_ONE="${labels[cur]}"
  for ((i = 0; i < n; i++)); do
    if (( ticks[i] )); then PICKED+=("${labels[i]}"); else LEFT_OUT+=("${labels[i]}"); fi
  done
  return 0
}

# choose_one "question" "label|description" ...: a radio list, the first item
# picked to start with. Sets PICKED_ONE.
choose_one() { _list one "$@"; }

# choose_many "question" "label|description[|off]" ...: a checkbox list,
# every item ticked to start with but those ending in |off. Sets PICKED and
# LEFT_OUT.
choose_many() { _list many "$@"; }

# picked LABEL: whether the last choose_many ticked LABEL.
picked() {
  local p
  for p in "${PICKED[@]}"; do [[ "$p" == "$1" ]] && return 0; done
  return 1
}
# ── end of questions ──────────────────────────────────────────────────────

# ── values ────────────────────────────────────────────────────────────────
WRITTEN_ENV=()    # keys write_env wrote this run
WRITTEN_SECRET=() # secrets set_secret set this run
SKIPPED=()        # what is left to do by hand: finish lists it

# write_env KEY VALUE: sets KEY='VALUE' in ENV_FILE, replacing any line of
# KEY, and sets $KEY. Creates ENV_FILE at mode 0600.
write_env() {
  local key="$1" value="$2" tmp sq="'\\''"
  [[ -e "$ENV_FILE" ]] || (umask 077 && : > "$ENV_FILE")
  tmp=$(mktemp)
  grep -vE "^${key}=" "$ENV_FILE" > "$tmp" || true
  printf "%s='%s'\n" "$key" "${value//\'/$sq}" >> "$tmp"
  cat "$tmp" > "$ENV_FILE"
  rm -f "$tmp"
  # 0600 also for a file that was there already, as copied from an example.
  if [[ -f "$ENV_FILE" ]]; then chmod 600 "$ENV_FILE"; fi
  printf -v "$key" '%s' "$value"
  WRITTEN_ENV+=("$key")
  done_ "wrote" "$key → $(tilde "$ENV_FILE")"
}

# set_secret NAME VALUE: a GitHub Actions secret, with gh. Left for later,
# and listed by finish, when gh is not ready.
set_secret() {
  local name="$1" value="$2"
  if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    if printf '%s' "$value" | gh secret set "$name" >/dev/null 2>&1; then
      WRITTEN_SECRET+=("$name")
      done_ "set" "GitHub secret $name"
      return
    fi
  fi
  SKIPPED+=("GitHub secret $name: gh secret set $name")
  warn "gh not ready: GitHub secret $name left for later"
}

# set_var NAME VALUE: a GitHub Actions variable, with gh.
set_var() {
  local name="$1" value="$2"
  if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    if gh variable set "$name" --body "$value" >/dev/null 2>&1; then
      done_ "set" "GitHub variable $name"
      return
    fi
  fi
  SKIPPED+=("GitHub variable $name: gh variable set $name")
  warn "gh not ready: GitHub variable $name left for later"
}

# open_url URL: opens it in the person's browser, WSL included.
open_url() {
  local url="$1"
  done_ "opening" "$url"
  # In the background: some openers wait for the browser to close.
  # explorer.exe exits 1 even when it opened the page.
  if   command -v wslview      >/dev/null 2>&1; then (wslview "$url" >/dev/null 2>&1 &)
  elif command -v explorer.exe >/dev/null 2>&1; then (explorer.exe "$url" >/dev/null 2>&1 &)
  elif command -v xdg-open     >/dev/null 2>&1; then (xdg-open "$url" >/dev/null 2>&1 &)
  elif command -v open         >/dev/null 2>&1; then (open "$url" >/dev/null 2>&1 &)
  else warn "no browser: open $url yourself"; fi
}

# ── flow ──────────────────────────────────────────────────────────────────

ARGS=()          # what parse_flags left: the script's own arguments
_STAGE_INDEX=0

# usage: the common flags, then the script's own USAGE.
usage() {
  printf 'Usage: %s [-y | --yes] [-h | --help]%s\n\n' "$SCRIPT" "${USAGE_ARGS:+ $USAGE_ARGS}"
  printf '  -y, --yes    Take every default without asking. Runs without a terminal.\n'
  printf '  -h, --help   Show this help.\n'
  [[ -n "$USAGE" ]] && printf '\n%s\n' "$USAGE"
  return 0
}

# own_flag FLAG: a script defines it to take a flag of its own; succeeds when
# it did. Unknown flags are an error.
own_flag() { return 1; }

# start "$@": reads the flags into YES and ARGS, then makes sure there is a
# terminal to ask on. Under `curl | bash` stdin is the script, so questions
# read /dev/tty; with --yes nothing is asked, so none is needed.
start() {
  while (( $# )); do
    case "$1" in
      -y | --yes) YES=1 ;;
      -h | --help) usage; exit 0 ;;
      --) shift; ARGS+=("$@"); break ;;
      -*) own_flag "$1" || { error "unknown flag $1"; usage >&2; exit 2; } ;;
      *) ARGS+=("$1") ;;
    esac
    shift
  done
  if [[ ! -t 0 ]] && (( ! YES )); then
    if { : < /dev/tty; } 2>/dev/null; then
      exec < /dev/tty
    else
      error "no terminal to ask on: run it with --yes"
      exit 1
    fi
  fi
}

# _clear: a fresh screen for each stage, so only it shows. Nothing in a log.
# With --yes nothing waits between screens, so none is cleared: what each
# stage printed, its warnings and errors, stays to read. Scrollback stays too.
_clear() {
  [[ -t 1 ]] && (( ! YES )) || return 0
  printf '\033[2J\033[H'
}

# pause "message": waits for Enter. --yes goes straight on.
pause() {
  if (( YES )); then return; fi
  printf '  %s%s%s ' "$DIM" "${1:-Press Enter to continue}" "$RESET"
  read -r _ || true
}

# emoji_of "Title": the stage's emoji, from STAGES.
emoji_of() {
  local s
  for s in "${STAGES[@]}"; do
    if [[ "${s#*|}" == "$1" ]]; then emoji "${s%%|*}"; return; fi
  done
  emoji '•'
}

# plan "line" ...: what a screen does, one short line each.
plan() {
  local line
  for line in "$@"; do step "$line"; done
  printf '\n'
}

# intro "line" ...: the opening screen. The box, 🧭 Contents with every
# stage of STAGES, then what the walkthrough does.
intro() {
  local i s
  _clear
  box "👾 8bit industries" "$(emoji "$EMOJI") $NAME" "${#STAGES[@]} stages · one screen each" "Ctrl-C stops it; safe to run again"
  heading "🧭 Contents"
  printf '\n'
  for ((i = 0; i < ${#STAGES[@]}; i++)); do
    s=${STAGES[i]}
    printf '  %2d. %s %s\n' $((i + 1)) "$(emoji "${s%%|*}")" "${s#*|}"
  done
  printf '\n'
  plan "$@"
  pause "Press Enter to start"
}

# stage "Title": a new screen. The box with the stage's number and title.
SECTION=""       # the stage now running: record files under it
stage() {
  _clear
  _LIST_ENDED=0
  _STAGE_INDEX=$((_STAGE_INDEX + 1))
  SECTION="$1"
  # The count beside the title, so the line with the script's name stays short.
  box "👾 8bit industries · stage $_STAGE_INDEX/${#STAGES[@]}" "$(emoji "$EMOJI") $NAME" "$(emoji_of "$1") $1"
  printf '\n'
}

# done_stage: the end of a screen; waits for Enter. A blank line before the
# prompt, unless the screen ended with a list, which printed one.
done_stage() {
  if (( ! _LIST_ENDED )); then printf '\n'; fi
  _LIST_ENDED=0
  pause "Press Enter for the next stage"
}

# ── what went where: the closing summary ─────────────────────────────────
SUMMARY_SECTIONS=() # the stages that recorded something, in order
SUMMARY_ITEMS=()    # "stage<TAB>what<TAB>where"

# record WHAT WHERE: one line of 📋 Summary, under the current stage.
record() {
  local s key known=0
  key="$(emoji_of "$SECTION") $SECTION"
  for s in "${SUMMARY_SECTIONS[@]}"; do
    if [[ "$s" == "$key" ]]; then known=1; break; fi
  done
  (( known )) || SUMMARY_SECTIONS+=("$key")
  SUMMARY_ITEMS+=("$key"$'\t'"$1"$'\t'"${2/#$HOME/\~}")
}

# summary: what each stage recorded, grouped per stage in the order they ran.
summary() {
  local sec item s what where width
  for sec in "${SUMMARY_SECTIONS[@]}"; do
    width=0
    for item in "${SUMMARY_ITEMS[@]}"; do
      IFS=$'\t' read -r s what where <<<"$item"
      if [[ "$s" == "$sec" && ${#what} -gt $width ]]; then width=${#what}; fi
    done
    tool_start "$sec"
    for item in "${SUMMARY_ITEMS[@]}"; do
      IFS=$'\t' read -r s what where <<<"$item"
      [[ "$s" == "$sec" ]] || continue
      printf '  %-*s  %s→%s %s\n' "$width" "$what" "$DIM" "$RESET" "$where"
    done
    tool_end
  done
}

# finish "next step" ...: the closing screen. The result box, 📋 Summary,
# what is left to do by hand, then what to do next.
finish() {
  local result s
  # The ✓ is padded like an emoji, so its text lines up with the line above.
  result="$(emoji "✓") done · ${#STAGES[@]} stages"
  _clear
  if (( ${#SKIPPED[@]} )); then result="$result · ${#SKIPPED[@]} left to do"; fi
  box "👾 8bit industries" "$(emoji "$EMOJI") $NAME" "$result"
  heading "📋 Summary"
  summary
  if (( ${#SKIPPED[@]} )); then
    printf '\n'; warn "Left to do:"
    for s in "${SKIPPED[@]}"; do note "  - $s"; done
  fi
  if (( $# )); then
    heading "👉 Next"
    printf '\n'
    plan "$@"
  fi
  printf '  %s%s✓ Done%s\n\n' "$BOLD" "$GREEN" "$RESET"
}

# ──────────────────────────────────────────────────────────────────────────
# STEPS: the script's own part, below. Set NAME, EMOJI, STAGES and USAGE,
# then run it from one function, called on the last line: bash then reads
# the whole file before the first question, so an edit mid-run can't break it.
# ──────────────────────────────────────────────────────────────────────────

# claude-rc's installer. Run it from a checkout (./install.sh), or straight
# from GitHub:
#
#   curl -fsSL https://raw.githubusercontent.com/8bit-industries/claude-rc/main/install.sh | bash
#
# claude-rc and its systemd unit are links into the checkout; claude-rc update
# pulls it. Safe to run again.

NAME="CLAUDE-RC INSTALLER"
EMOJI="🕹️"
SCRIPT="install.sh"
USAGE="  Piped from curl, the flags go after: bash -s -- --yes

  CLAUDE_RC_DIR   Where the checkout goes (skips the question).
  CLAUDE_RC_REPO  The repository to clone (default: GitHub)."

REPO_URL="${CLAUDE_RC_REPO:-https://github.com/8bit-industries/claude-rc.git}"
BIN="$HOME/.local/bin"
UNITS="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
DEFAULT_DIR="$HOME/.8bit/claude-rc"
SETUP_URL="https://code.claude.com/docs/en/setup"
DIR="" # the checkout the links point into

# here: the checkout this script runs from. Empty under `curl | bash`, where
# the script comes from stdin rather than a file.
here() {
  local f="${BASH_SOURCE[0]:-}" d
  [[ -n "$f" && -f "$f" ]] || return 0
  d=$(cd "$(dirname "$(readlink -f "$f")")" && pwd)
  [[ -f "$d/src/claude-rc" ]] && printf '%s' "$d"
  return 0
}

# check_tools: what claude-rc needs; a missing one is left to do.
check_tools() {
  local tool where
  for tool in systemctl systemd-escape python3 git claude; do
    if where=$(command -v "$tool" 2>/dev/null); then
      done_ "found" "$tool"
      record "$tool" "$where"
    elif [[ "$tool" == claude ]]; then
      warn "claude not found: the desktop app is not enough"
      SKIPPED+=("Claude Code CLI: install it from $SETUP_URL")
    else
      warn "$tool not found"
      SKIPPED+=("$tool: install it")
    fi
  done
}

# location: where the checkout goes. $CLAUDE_RC_DIR, or a list.
location() {
  local where=""
  if [[ -n "${CLAUDE_RC_DIR:-}" ]]; then
    DIR="$CLAUDE_RC_DIR"
    note "CLAUDE_RC_DIR is set."
  else
    # shellcheck disable=SC2088  # the labels the list shows, not paths
    choose_one "Where should the checkout go?" \
      "$(tilde "$DEFAULT_DIR")|the default: press Enter" \
      "~/.local/share/claude-rc|" \
      "somewhere else|you type a folder" || exit 1
    case "$PICKED_ONE" in
      "somewhere else")
        ask where "Folder:" || where=""
        [[ -n "$where" ]] || { error "No folder given."; exit 1; }
        DIR="$where"
        ;;
      *) DIR="$PICKED_ONE" ;;
    esac
    [[ "$DIR" == "~"* ]] && DIR="$HOME${DIR#\~}"
    DIR="${DIR%/}"
  fi
  done_ "using" "$(tilde "$DIR")"
  record "checkout" "$DIR"
}

# fetch DIR: clone the repository into DIR, or update the checkout there.
fetch() {
  local dir="$1"
  # The checkout is a repository of its own, whatever a git hook hands down:
  # its GIT_DIR, GIT_INDEX_FILE and the rest would override `git -C` and
  # point at the repository being committed. The settings of `git -c` stay.
  # Not with mapfile, as actions' scripts do: under `curl | bash`, mapfile
  # makes bash lose a key typed at the next prompt. The names hold no space.
  # shellcheck disable=SC2207
  git_local=($(git rev-parse --local-env-vars 2>/dev/null | grep -vxE 'GIT_CONFIG_(PARAMETERS|COUNT)' || true))
  unset "${git_local[@]}" git_local
  if [[ -d "$dir/.git" ]]; then
    if ! git -C "$dir" pull --quiet --ff-only; then
      error "Can't update $(tilde "$dir"): commit or stash your changes there."
      return 1
    fi
    done_ "updated" "$(tilde "$dir")"
    record "updated" "$dir"
  else
    if [[ -e "$dir" && -n "$(ls -A "$dir" 2>/dev/null)" ]]; then
      error "$(tilde "$dir") exists and isn't a claude-rc checkout."
      return 1
    fi
    mkdir -p "$(dirname "$dir")"
    if ! git clone --quiet "$REPO_URL" "$dir"; then
      error "Can't clone $REPO_URL."
      return 1
    fi
    done_ "cloned" "claude-rc → $(tilde "$dir")"
    record "cloned" "$dir"
  fi
}

# link DIR: link claude-rc and its unit from the checkout in DIR.
link() {
  local dir="$1"
  mkdir -p "$BIN" "$UNITS"
  ln -sf "$dir/src/claude-rc" "$BIN/claude-rc"
  ln -sf "$dir/src/claude-rc@.service" "$UNITS/claude-rc@.service"
  systemctl --user daemon-reload 2>/dev/null || true
  done_ "linked" "$(tilde "$BIN")/claude-rc"
  done_ "linked" "$(tilde "$UNITS")/claude-rc@.service"
  record "claude-rc" "$BIN/claude-rc"
  record "claude-rc@.service" "$UNITS/claude-rc@.service"
  case ":$PATH:" in
    *":$BIN:"*) ;;
    *)
      warn "$(tilde "$BIN") isn't on your PATH."
      SKIPPED+=("PATH: add $(tilde "$BIN") to it")
      ;;
  esac
}

run() {

start "$@"

DIR=$(here)
if [[ -n "$DIR" ]]; then
  STAGES=("🧰|Prerequisites" "🔗|Links")
else
  STAGES=("🧰|Prerequisites" "📍|Location" "⬇️|Download" "🔗|Links")
fi

intro "Downloads claude-rc and installs it and its systemd user unit." \
  "Nothing starts until you run claude-rc install in a folder."

stage "Prerequisites"
plan "Checks for systemd, python3, git and the Claude Code CLI." \
  "Remote Control needs a Pro, Max, Ultra, Team or Enterprise plan."
check_tools
done_stage

if [[ ${#STAGES[@]} -eq 4 ]]; then
  stage "Location"
  plan "Picks where the claude-rc checkout lives."
  location
  done_stage

  stage "Download"
  plan "Gets claude-rc from $(tilde "$REPO_URL")."
  fetch "$DIR" || exit 1
  done_stage
fi

stage "Links"
plan "Links claude-rc into $(tilde "$BIN") and its unit into $(tilde "$UNITS")."
link "$DIR"
done_stage

finish "Serve a folder: cd into it, then run claude-rc install." \
  "Update later with claude-rc update."
}

run "$@"; exit
