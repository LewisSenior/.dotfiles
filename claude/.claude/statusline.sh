#!/usr/bin/env bash
# Default: powerline rows in the starship gruvbox palette (needs a Nerd Font); --plain for text only
# Row 1: dir  git  worktree  PR   session name (or first prompt) · live summary
# Row 2: model · effort  ctx bar  5h / 7d usage bars with reset times  cost
input=$(cat)

cwd=$(jq -r '.workspace.current_dir // empty' <<<"$input")
dir="${cwd/#$HOME/\~}"
model=$(jq -r '.model.display_name // empty' <<<"$input")
ctx=$(jq -r '.context_window.used_percentage // empty' <<<"$input")
cost=$(jq -r '.cost.total_cost_usd // empty' <<<"$input")
name=$(jq -r '.session_name // empty' <<<"$input")
session_id=$(jq -r '.session_id // empty' <<<"$input")
transcript=$(jq -r '.transcript_path // empty' <<<"$input")

# Fall back to the first real user prompt when the session has no name/title yet
if [[ -z "$name" && -f "$transcript" ]]; then
  name=$(jq -r 'select(.type=="user") | .message.content
    | if type=="string" then . else ([.[]? | select(.type=="text") | .text] | first // "") end
    | select(length > 0 and (startswith("<") | not))' "$transcript" 2>/dev/null \
    | head -1 | tr '\n' ' ' | cut -c1-50)
  [[ -n "$name" ]] && name="“${name% }…”"
fi

# Live "currently doing" summary: regenerated in the background by Haiku at most
# every SUMMARY_INTERVAL seconds, and only when the transcript has grown since.
SUMMARY_INTERVAL=600
cache_dir="$HOME/.cache/claude-statusline"
summary=""
if [[ -n "$session_id" && -f "$transcript" ]]; then
  mkdir -p "$cache_dir"
  summary_file="$cache_dir/$session_id.summary"
  lines_file="$cache_dir/$session_id.lines"
  lock_dir="$cache_dir/$session_id.lock"

  [[ -f "$summary_file" ]] && summary=$(<"$summary_file")

  now=$(date +%s)
  age=$(( now - $(stat -c %Y "$summary_file" 2>/dev/null || echo 0) ))
  current_lines=$(wc -l <"$transcript")
  last_lines=$(cat "$lines_file" 2>/dev/null || echo 0)

  # Clear a lock left behind by a crashed run
  if [[ -d "$lock_dir" ]] && (( now - $(stat -c %Y "$lock_dir") > 300 )); then
    rmdir "$lock_dir" 2>/dev/null
  fi

  if (( age >= SUMMARY_INTERVAL && current_lines > last_lines )) && mkdir "$lock_dir" 2>/dev/null; then
    (
      trap 'rmdir "$lock_dir" 2>/dev/null' EXIT
      recent=$(jq -r 'select(.type=="user" or .type=="assistant")
        | .type as $role
        | .message.content
        | (if type=="string" then . else ([.[]? | select(.type=="text") | .text] | join(" ")) end)
        | select(length > 0 and (startswith("<") | not))
        | "\($role): \(.[0:400])"' "$transcript" 2>/dev/null | tail -n 30)
      [[ -z "$recent" ]] && exit 0
      result=$(cd "$cache_dir" && printf '<transcript>\n%s\n</transcript>\n\nWhat is this session currently working on?' "$recent" \
        | timeout 60 claude -p --model haiku --no-session-persistence --strict-mcp-config --setting-sources "" \
            --system-prompt "You label coding sessions. You are given the tail of a transcript between a user and a coding assistant; you are NOT a participant and must not reply to it. Output only a lowercase phrase of at most 8 words, no trailing punctuation, naming the task currently in progress, e.g. 'fixing tenant scope in order export'." 2>/dev/null \
        | head -1 | tr -d '\r' | cut -c1-60)
      if [[ -n "$result" ]]; then
        printf '%s' "$result" >"$summary_file"
        echo "$current_lines" >"$lines_file"
      else
        touch "$summary_file" # back off for a full interval rather than retrying every render
      fi
    ) </dev/null >/dev/null 2>&1 &
    disown
  fi
fi

# Unit separator rather than tab, so empty fields don't collapse under `read`
IFS=$'\x1f' read -r effort wt_name wt_branch pr_num pr_url pr_state pr_kind \
  rl5_pct rl5_reset rl7_pct rl7_reset < <(jq -r '[
    .effort.level, (.worktree.name // .workspace.git_worktree), .worktree.branch,
    .pr.number, .pr.url, .pr.review_state, .pr.kind,
    .rate_limits.five_hour.used_percentage, .rate_limits.five_hour.resets_at,
    .rate_limits.seven_day.used_percentage, .rate_limits.seven_day.resets_at
  ] | map(. // "" | tostring) | join("\u001f")' <<<"$input")

# Git branch plus `*` when dirty, cached for 5s per session so large repos stay fast
git_info=""
if [[ -n "$cwd" ]] && git -C "$cwd" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  git_cache="$cache_dir/${session_id:-nosession}.git"
  if [[ -f "$git_cache" ]] && (( $(date +%s) - $(stat -c %Y "$git_cache") < 5 )) \
     && [[ "$(head -1 "$git_cache")" == "$cwd" ]]; then
    git_info=$(sed -n 2p "$git_cache")
  else
    branch=$(git -C "$cwd" --no-optional-locks branch --show-current 2>/dev/null)
    [[ -z "$branch" ]] && branch=$(git -C "$cwd" --no-optional-locks rev-parse --short HEAD 2>/dev/null)
    dirty=""
    [[ -n "$(git -C "$cwd" --no-optional-locks status --porcelain 2>/dev/null | head -1)" ]] && dirty="*"
    git_info="$branch$dirty"
    mkdir -p "$cache_dir"
    printf '%s\n%s\n' "$cwd" "$git_info" >"$git_cache"
  fi
fi

# ---- Rendering ----
DIM=$'\033[02m' RST=$'\033[00m'
SEP="${DIM} │ ${RST}"
cols=${COLUMNS:-200}

# Green below 70%, yellow below 90%, red from there
pct_color() {
  local p=${1%.*}
  if (( p >= 90 )); then echo 31; elif (( p >= 70 )); then echo 33; else echo 32; fi
}

# Coloured filled segment, dim remainder: bar <pct> <width>
bar() {
  local p=${1%.*} w=$2 filled i out=""
  (( filled = (p * w + 50) / 100, filled > w ? filled = w : 0 ))
  out+=$'\033['"$(pct_color "$p")m"
  for (( i = 0; i < filled; i++ )); do out+="━"; done
  out+="$RST$DIM"
  for (( i = filled; i < w; i++ )); do out+="━"; done
  printf '%s%s' "$out" "$RST"
}

# Printable width, ignoring SGR colours and OSC 8 links
vlen() {
  local LC_ALL=C.UTF-8 s
  s=$(sed -E $'s/\x1b\\[[0-9;]*m//g; s/\x1b\\]8;;[^\a]*\a//g' <<<"$1")
  echo "${#s}"
}

# Original text style, kept as a fallback: statusline.sh --plain
render_plain() {
  # Row 1: where you are (dir, git, worktree, PR) then what the session is doing
  row1="${DIM}$(whoami)@$(hostname -s):${RST}"$'\033[01;34m'"$dir$RST"
  [[ -n "$git_info" ]] && row1+="  "$'\033[35m'"⎇ $git_info$RST"
  if [[ -n "$wt_name" ]]; then
    wt="⊞ $wt_name"
    [[ -n "$wt_branch" && "$wt_branch" != "${git_info%\*}" ]] && wt+=" ($wt_branch)"
    row1+="  "$'\033[36m'"$wt$RST"
  fi
  if [[ -n "$pr_num" ]]; then
    case "$pr_state" in
      approved) pc=32 pi="✓" ;; changes_requested) pc=31 pi="✗" ;; draft) pc=02 pi="◌" ;; *) pc=33 pi="●" ;;
    esac
    label="$([[ "$pr_kind" == mr ]] && echo MR || echo PR) #$pr_num $pi${pr_state:+ ${pr_state//_/ }}"
    # OSC 8 hyperlink so the PR is clickable in supporting terminals
    row1+="  "$'\033]8;;'"$pr_url"$'\a\033['"${pc}m$label$RST"$'\033]8;;\a'
  fi

  # Session title and live summary take whatever width is left, truncated with …
  if [[ -n "$name" || -n "$summary" ]]; then
    avail=$(( cols - $(vlen "$row1") - 3 - 4 ))
    if (( avail >= 12 )); then
      export LC_ALL=C.UTF-8
      t="$name" s="$summary"
      if (( ${#t} > avail )); then t="${t:0:avail-1}…" s=""
      elif [[ -n "$s" ]]; then
        room=$(( avail - ${#t} - (${#t} ? 3 : 0) ))
        if (( room < 8 )); then s=""; elif (( ${#s} > room )); then s="${s:0:room-1}…"; fi
      fi
      tail=""
      [[ -n "$t" ]] && tail+=$'\033[01;33m'"$t$RST"
      [[ -n "$s" ]] && tail+="${t:+ }$DIM${t:+· }$s$RST"
      [[ -n "$tail" ]] && row1+="$SEP$tail"
    fi
  fi

  # Row 2: model and meters, shrinking to fit: build_row2 <ctx bar> <limit bar> <show resets>
  build_row2() {
    local cw=$1 lw=$2 resets=$3 m s out="" part
    local -a parts=()
    if [[ -n "$model" ]]; then
      m="${model/ context)/)}"
      [[ -n "$effort" ]] && m+=" $DIM·$RST $effort"
      parts+=("$m")
    fi
    meter() { # label pct width
      if (( $3 > 0 )); then printf '%s %s %.0f%%' "$DIM$1$RST" "$(bar "$2" "$3")" "$2"
      else printf '%s \033[%sm%.0f%%%s' "$DIM$1$RST" "$(pct_color "$2")" "$2" "$RST"; fi
    }
    [[ -n "$ctx" ]] && parts+=("$(meter ctx "$ctx" "$cw")")
    if [[ -n "$rl5_pct" ]]; then
      s=$(meter 5h "$rl5_pct" "$lw")
      [[ $resets == 1 && -n "$rl5_reset" ]] && s+=" $DIM↻ $(date -d "@$rl5_reset" +%H:%M)$RST"
      parts+=("$s")
    fi
    if [[ -n "$rl7_pct" ]]; then
      s=$(meter 7d "$rl7_pct" "$lw")
      [[ $resets == 1 && -n "$rl7_reset" ]] && s+=" $DIM↻ $(date -d "@$rl7_reset" '+%a %H:%M')$RST"
      parts+=("$s")
    fi
    [[ -n "$cost" ]] && parts+=("$(printf '$%.2f' "$cost")")
    for part in "${parts[@]}"; do out+="${out:+$SEP}$part"; done
    printf '%s' "$out"
  }

  for layout in "10 6 1" "6 4 1" "6 4 0" "0 0 0"; do
    row2=$(build_row2 $layout)
    (( $(vlen "$row2") <= cols - 4 )) && break
  done

  printf '%s' "$row1"
  # Spacer row between the two rows: a braille blank, invisible but not whitespace,
  # so it isn't trimmed the way empty and no-break-space rows were
  [[ -n "$row2" ]] && printf '\n\u2800\n%s' "$row2"
}

# ---- Powerline style (default): gruvbox palette shared with ~/.config/starship.toml ----
# Claude Code rounds truecolor to the 256-colour palette, where gruvbox's warm greys turn
# pink (#504945 -> #875f5f), so the neutrals are pure greys that land on the grey ramp
FG0=fbf1c7 BG1=3a3a3a BG2=626262 BG3=6c6c6c GRAY=8a8a8a BLUE=458588 AQUA=689d6a
GREEN=98971a ORANGE=d65d0e PURPLE=b16286 RED=cc241d YELLOW=d79921
fg() { printf '\033[38;2;%d;%d;%dm' "0x${1:0:2}" "0x${1:2:2}" "0x${1:4:2}"; }
bg() { printf '\033[48;2;%d;%d;%dm' "0x${1:0:2}" "0x${1:2:2}" "0x${1:4:2}"; }
pl_color() {
  local p=${1%.*}
  if (( p >= 90 )); then echo $RED; elif (( p >= 70 )); then echo $YELLOW; else echo $GREEN; fi
}

# Segments: rounded cap on the first, arrow between colours, thin arrow within one colour
pl_line="" pl_bg=""
seg() { # seg <bg> <text>
  if [[ -z "$pl_bg" ]]; then pl_line+="$(fg "$1")"$''
  elif [[ "$pl_bg" == "$1" ]]; then pl_line+="$(bg "$1")$(fg $GRAY)"$''
  else pl_line+="$(fg "$pl_bg")$(bg "$1")"$''; fi
  pl_line+="$(bg "$1")$(fg $FG0) $2 "
  pl_bg=$1
}
seg_end() { [[ -n "$pl_bg" ]] && pl_line+="$RST$(fg "$pl_bg")"$''"$RST"; pl_bg=""; }

# Solid bar with eighth-cell precision on a BG1 block track. The partial cell sits on the
# track colour, so the fill runs straight into the track with no gap: pl_bar <pct> <width>
pl_bar() {
  local p=${1%.*} w=$2 eighths full part i out
  local -a partial=('' '▏' '▎' '▍' '▌' '▋' '▊' '▉')
  (( p > 100 )) && p=100
  (( eighths = (p * w * 8 + 50) / 100, full = eighths / 8, part = eighths % 8 ))
  out="$(fg "$(pl_color "$p")")"
  for (( i = 0; i < full; i++ )); do out+="█"; done
  if (( part )); then out+="$(bg $BG1)${partial[part]}$RST$(fg "$(pl_color "$p")")"; (( full++ )); fi
  out+="$(fg $BG1)"
  for (( i = full; i < w; i++ )); do out+="█"; done
  printf '%s%s' "$out" "$(fg $FG0)"
}

render_powerline() {
  # Row 1: path, git, worktree, PR, then the session title and summary
  pl_line=""
  seg $ORANGE $'\uf07c'" $dir"
  [[ -n "$git_info" ]] && seg $YELLOW $''" $git_info"
  if [[ -n "$wt_name" ]]; then
    wt="$wt_name"
    [[ -n "$wt_branch" && "$wt_branch" != "${git_info%\*}" ]] && wt+=" ($wt_branch)"
    seg $PURPLE $'\U000f0645'" $wt"
  fi
  if [[ -n "$pr_num" ]]; then
    case "$pr_state" in
      approved) pb=$GREEN pi="✓" ;; changes_requested) pb=$RED pi="✗" ;; draft) pb=$BG3 pi="◌" ;; *) pb=$BLUE pi="●" ;;
    esac
    label=$''" $([[ "$pr_kind" == mr ]] && echo MR || echo PR) #$pr_num $pi${pr_state:+ ${pr_state//_/ }}"
    # OSC 8 hyperlink so the PR is clickable in supporting terminals
    seg "$pb" $'\033]8;;'"$pr_url"$'\a'"$label"$'\033]8;;\a'
  fi
  seg_end
  local row1=$pl_line

  # Session title and live summary take whatever width is left, truncated with …
  if [[ -n "$name" || -n "$summary" ]]; then
    local avail=$(( cols - $(vlen "$row1") - 2 - 4 ))
    if (( avail >= 12 )); then
      local LC_ALL=C.UTF-8 t="$name" s="$summary" room tail=""
      if (( ${#t} > avail )); then t="${t:0:avail-1}…" s=""
      elif [[ -n "$s" ]]; then
        room=$(( avail - ${#t} - (${#t} ? 3 : 0) ))
        if (( room < 8 )); then s=""; elif (( ${#s} > room )); then s="${s:0:room-1}…"; fi
      fi
      [[ -n "$t" ]] && tail+=$'\033[01m'"$(fg $YELLOW)$t$RST"
      [[ -n "$s" ]] && tail+="${t:+ }$(fg $GRAY)${t:+· }$s$RST"
      row1+="  $tail"
    fi
  fi

  # Row 2: plain text under the blocks, so row 1 stays the prominent one; shrinks to fit.
  local layout row2 cw lw resets s part
  local gap="   " label=$(fg $GRAY) val=$(fg $FG0)
  meter() { # meter <label> <pct> <width>; fixed-width percentage so the row doesn't shift
    if (( $3 > 0 )); then printf '%s%s %s %s%3.0f%%' "$label" "$1" "$(pl_bar "$2" "$3")" "$val" "$2"
    else printf '%s%s %s%3.0f%%%s' "$label" "$1" "$(fg "$(pl_color "$2")")" "$2" "$val"; fi
  }
  for layout in "10 6 1" "6 4 1" "6 4 0" "0 0 0"; do
    read -r cw lw resets <<<"$layout"
    local -a parts=()
    if [[ -n "$model" ]]; then
      s=$'\033[01m'"$(fg $BLUE)"$'\U000f06a9'" ${model/ context)/)}$RST"
      [[ -n "$effort" ]] && s+=" $label·$val $effort"
      parts+=("$s")
    fi
    [[ -n "$ctx" ]] && parts+=("$(meter ctx "$ctx" "$cw")")
    if [[ -n "$rl5_pct" ]]; then
      s=$(meter 5h "$rl5_pct" "$lw")
      [[ $resets == 1 && -n "$rl5_reset" ]] && s+=" $label↻ $(date -d "@$rl5_reset" +%H:%M)"
      parts+=("$s")
    fi
    if [[ -n "$rl7_pct" ]]; then
      s=$(meter 7d "$rl7_pct" "$lw")
      [[ $resets == 1 && -n "$rl7_reset" ]] && s+=" $label↻ $(date -d "@$rl7_reset" '+%a %H:%M')"
      parts+=("$s")
    fi
    [[ -n "$cost" ]] && parts+=("$val$(printf '$%.2f' "$cost")")
    row2=""
    for part in "${parts[@]}"; do row2+="${row2:+$gap}$part$RST"; done
    (( $(vlen "$row2") <= cols - 4 )) && break
  done
  (( ${#parts[@]} )) || row2=""

  printf '%s' "$row1"
  # Spacer row between the two rows: a braille blank, invisible but not whitespace,
  # so it isn't trimmed the way empty and no-break-space rows were
  [[ -n "$row2" ]] && printf '\n\u2800\n%s' "$row2"
}

if [[ "${1:-}" == --plain ]]; then render_plain; else render_powerline; fi
