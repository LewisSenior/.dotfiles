#!/usr/bin/env bash
# CallMix: a virtual sink carrying your mic + whatever you are hearing, so a
# single device records both sides of a call.
#
# The sink is always present so it can be picked in a recorder, but the loopbacks
# feeding it are built only while something is actually recording CallMix.monitor.
# A loopback on the Bluetooth monitor keeps the A2DP transport permanently
# acquired, and the headset gives audio to whichever device is streaming — so a
# always-on loopback silently stops a phone from ever taking the headset over.
set -u

# The sway laptop's card splits the jack mic and the internal mic into separate
# sources, so the jack is checked by hand there. Elsewhere (Omarchy's sof_sdw) a
# single source follows the jack itself and the default source is right.
LEGACY_CARD=pci-0000_00_1f.3-platform-skl_hda_dsp_generic.HiFi__hw_sofhdadsp
LEGACY_JACK_MIC="alsa_input.${LEGACY_CARD}__source"
LEGACY_DMIC="alsa_input.${LEGACY_CARD}_6__source"
LOCK="${XDG_RUNTIME_DIR:-/tmp}/callmix-setup.lock"

# Apps that latch onto whatever mic existed at launch and never re-read the
# default. Their capture streams get moved for them, which they cannot detect.
STICKY_APPS="teams-for-linux"

source_names() { pactl list short sources 2>/dev/null | awk '{print $2}'; }

source_index() { pactl list short sources 2>/dev/null | awk -v n="$1" '$2 == n {print $1; exit}'; }

sink_exists() { pactl list short sinks 2>/dev/null | awk '{print $2}' | grep -qx CallMix; }

# Bluetooth capture sources as "name loopback". WirePlumber 0.5 keeps a virtual
# headset mic (bluez5.loopback=true) present even in A2DP; reading it is what
# makes autoswitch move the card to HSP/HFP. The real mic node only exists once
# the card is already in HSP/HFP.
bt_mics() {
  pactl list sources 2>/dev/null | awk '
    function flush() { if (name ~ /^bluez_input\./) print name, lb + 0; name = ""; lb = 0 }
    /^Source #/ { flush() }
    /^\tName: / { name = $2 }
    /bluez5\.loopback = "true"/ { lb = 1 }
    END { flush() }'
}

# The real mic only, so its presence means a call app has already put the card
# in HSP/HFP. Never force that switch here — it drops LDAC.
bt_live_mic() { bt_mics | awk '$2 == 0 {print $1; exit}'; }

bt_virtual_mic() { bt_mics | awk '$2 == 1 {print $1; exit}'; }

desired_out() {
  local out
  out=$(source_names | grep -m1 '^bluez_output\..*\.monitor$')
  if [ -z "$out" ]; then
    out=$(pactl get-default-sink 2>/dev/null)
    case "$out" in
      "" | CallMix) out=$(pactl list short sinks 2>/dev/null | awk '$2 ~ /^alsa_output\./ {print $2; exit}') ;;
    esac
    [ -n "$out" ] && out="$out.monitor"
  fi
  echo "$out"
}

builtin_mic() {
  local mic
  if source_names | grep -qx "$LEGACY_DMIC"; then
    if [ "$(amixer -c 0 cget iface=CARD,name='Mic Jack' 2>/dev/null | grep -o 'values=\(on\|off\)')" = "values=on" ]; then
      echo "$LEGACY_JACK_MIC"
    else
      echo "$LEGACY_DMIC"
    fi
    return
  fi
  mic=$(pactl get-default-source 2>/dev/null)
  case "$mic" in
    alsa_input.*) echo "$mic" ;;
    *) source_names | grep -m1 '^alsa_input\.' ;;
  esac
}

# The mic CallMix's own leg reads. The real Bluetooth node rather than the
# virtual one, so the leg never counts towards autoswitch and cannot hold the
# card in HSP/HFP after the call app lets go.
desired_mic() {
  local bt
  bt=$(bt_live_mic)
  if [ -n "$bt" ]; then echo "$bt"; else builtin_mic; fi
}

# Where a sticky app's capture belongs. During a call that is the virtual
# Bluetooth mic: autoswitch only watches that one, so an app parked on the real
# node would let the card drop back to A2DP mid-call.
app_mic() {
  local virt
  if [ -n "$(bt_live_mic)" ]; then
    virt=$(bt_virtual_mic)
    if [ -n "$virt" ]; then echo "$virt"; else bt_live_mic; fi
  else
    builtin_mic
  fi
}

# How many streams are actively recording CallMix.monitor. Our own loopbacks read
# the hardware and write into CallMix, so they never count themselves. Corked
# readers must not count: Firefox parks a paused stream on its selected input
# indefinitely, which would hold the legs — and the headset — up forever.
callmix_readers() {
  local idx
  idx=$(source_index CallMix.monitor)
  if [ -z "$idx" ]; then
    echo 0
    return
  fi
  pactl list source-outputs 2>/dev/null | awk -v want="$idx" '
    function flush() { if (src == want && corked == "no") n++; src = ""; corked = "" }
    /^Source Output #/ { flush() }
    /^\tSource: / { src = $2 }
    /^\tCorked: / { corked = $2 }
    END { flush(); print n+0 }'
}

loaded_sources() {
  pactl list short modules 2>/dev/null |
    awk '$2 == "module-loopback" && /sink=CallMix/ {
      for (i = 1; i <= NF; i++) if ($i ~ /^source=/) { sub(/^source=/, "", $i); print $i }
    }' | sort
}

retarget_apps() {
  local mic="$1" want idx bt name
  want=$(source_index "$mic")
  [ -n "$want" ] || return 0

  # Only stream indexes already on the wrong source, so a move never re-triggers
  # itself through the event it generates.
  # Never off a Bluetooth source: a live capture there is what autoswitch is
  # acting on, and moving it away would cancel a call's switch to HSP/HFP.
  bt=" $(for name in $(bt_mics | awk '{print $1}'); do source_index "$name"; done | tr '\n' ' ')"

  for idx in $(pactl list source-outputs 2>/dev/null | awk -v apps=" $STICKY_APPS " -v want="$want" -v bt="$bt" '
    function flush() {
      if (idx != "" && index(apps, " " bin " ") && src != want && !index(bt, " " src " ")) print idx
      idx = ""; src = ""; bin = ""
    }
    /^Source Output #/ { flush(); idx = substr($3, 2) }
    /^\tSource: / { src = $2 }
    /application\.process\.binary = / { bin = $3; gsub(/"/, "", bin) }
    END { flush() }
  '); do
    pactl move-source-output "$idx" "$mic" 2>/dev/null
  done
}

ensure_sink() {
  sink_exists && return 0
  pactl load-module module-null-sink \
    sink_name=CallMix \
    sink_properties=device.description=CallMix >/dev/null
}

# Only the loopbacks. The null sink pins no hardware, so it is left in place to
# stay selectable; a loopback pinned to a device that later disappears wedges the
# whole graph, so it must never outlive us.
unload_legs() {
  local id
  for id in $(pactl list short modules 2>/dev/null |
    awk '$2 == "module-loopback" && /sink=CallMix/ {print $1}'); do
    pactl unload-module "$id" 2>/dev/null
  done
}

build_legs() {
  local src
  # F1 mutes @DEFAULT_SINK@; if CallMix was ever the default it gets muted, and
  # WirePlumber restores that mute on every recreate — a muted sink records silence.
  pactl set-sink-mute CallMix 0
  for src in "$1" "$2"; do
    pactl load-module module-loopback \
      source="$src" \
      sink=CallMix \
      latency_msec=50 \
      adjust_time=0 \
      source_dont_move=true \
      sink_dont_move=true >/dev/null
  done
}

reconcile() {
  local mic out
  ensure_sink

  # Retargeting is gated on recording for the same reason the loopbacks are, and
  # it is the more dangerous of the two: the Bluetooth mic exists only in
  # HSP/HFP, so parking a sticky app's live capture on it makes that app hold the
  # headset in call mode. Nothing then releases it — the held profile is what
  # keeps the mic present, so desired_mic keeps returning it. A retarget outside a
  # recording has no one to serve and can wedge the card for days.
  if [ "$(callmix_readers)" -gt 0 ]; then
    mic=$(desired_mic)
    out=$(desired_out)
    retarget_apps "$(app_mic)"
    [ -n "$mic" ] && [ -n "$out" ] || return 0
    if [ "$(loaded_sources)" != "$(printf '%s\n%s\n' "$out" "$mic" | sort)" ]; then
      unload_legs
      build_legs "$out" "$mic"
    fi
  elif [ -n "$(loaded_sources)" ]; then
    unload_legs
  fi
}

# One watcher is enough; a sway reload re-runs this script (and on Omarchy it
# runs as callmix.service), and the instance
# already holding the lock keeps the graph correct on its own.
exec 9>"$LOCK"
flock -n 9 || exit 0

trap 'unload_legs' EXIT INT TERM

# pactl subscribe exits when the server does, and the pipewire units are all
# Restart=on-failure behind enabled sockets — so the server restarting itself is
# a routine event, not an exceptional one. Letting that end the script is the
# worst of the failure modes available: the trap unloads only the loopbacks, so
# the null sink outlives us and CallMix keeps appearing in every recorder's
# device list with no legs and nobody left to build them. It records silence, and
# nothing says otherwise until a sway reload. So reconnect instead, and reconcile
# on each attempt — a server restart destroys the null sink too, and only
# reconcile puts it back.
while :; do
  reconcile
  subscribed_at=$SECONDS

  # Switching a Bluetooth card between A2DP and HSP/HFP destroys and recreates its
  # nodes, which permanently kills a loopback pinned to them, so rebuild on device
  # changes too — not just when a recorder comes and goes.
  pactl subscribe 2>/dev/null | while read -r event; do
    case "$event" in
      *"on card"* | *"on source"* | *"on sink"*) ;;
      *) continue ;;
    esac
    # Coalesce the burst, but cap the wait: unrelated traffic (every pactl
    # invocation on the system emits client events) must not defer this forever.
    settle_until=$((SECONDS + 3))
    while [ "$SECONDS" -lt "$settle_until" ] && read -r -t 1 _; do :; done
    reconcile
  done

  # A subscription that died immediately means the server is still down, so back
  # off rather than spin on a long outage. One that lasted was a live server going
  # away, and the graph needs rebuilding while the user may still be recording.
  if [ $((SECONDS - subscribed_at)) -lt 5 ]; then
    sleep 5
  else
    sleep 1
  fi
done
