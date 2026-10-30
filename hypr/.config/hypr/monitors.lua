-- See https://wiki.hypr.land/Configuring/Basics/Monitors/
-- List current monitors and supported resolutions with: hyprctl monitors all

local omarchy_gdk_scale = 2
local omarchy_monitor_scale = "auto"

hl.env("GDK_SCALE", tostring(omarchy_gdk_scale))
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = omarchy_monitor_scale })

-- External displays, carried over from the kanshi profiles (~/.dotfiles/kanshi,
-- still used on sway). Each rule only applies while that display is connected,
-- so no profiles are needed. Matched by description, which Hyprland words
-- differently from kanshi (LG is "LG Electronics", not "Goldstar Company Ltd"):
-- check the exact string with `hyprctl monitors` if one isn't picked up.
hl.monitor({ output = "desc:Philips Consumer Electronics Company 32M2N6800M 1322131231233", mode = "3840x2160", position = "0x0", scale = 1.5 })
hl.monitor({ output = "desc:Philips Consumer Electronics Company 32M2N6800M AU82432000986", mode = "3840x2160", position = "0x0", scale = 1.5 })
hl.monitor({ output = "desc:LG Electronics LG ULTRAWIDE 411NTDV14834", mode = "3440x1440", position = "0x0", scale = 1 })
hl.monitor({ output = "desc:LG Electronics LG ULTRAFINE 411NTFA69971", mode = "3840x2160", position = "0x0", scale = 1.5 })
hl.monitor({ output = "desc:Unknown HP VH240a 6CM9091RQ2", mode = "1920x1080", position = "0x0", scale = 1 })
hl.monitor({ output = "desc:Unknown HP VH240a 6CM9291MWJ", mode = "1920x1080", position = "1920x0", scale = 1 })

-- Every kanshi profile turned the laptop screen off when docked. Hand that to
-- Omarchy's own toggle, and turn it back on ourselves when undocked: when the
-- last external display goes, Hyprland adds a placeholder FALLBACK output, which
-- Omarchy's check counts as an external display, so it never re-enables the
-- laptop screen. This check ignores placeholder/headless outputs. The pause lets
-- the display change settle first. Also run at login, for logging in docked.
local real_external_active = [[hyprctl monitors -j | jq -e 'any(.[]; .name | test("^(eDP|LVDS|DSI)-|^FALLBACK$|^HEADLESS-") | not)' >/dev/null]]

local function laptop_off_when_docked()
  hl.exec_cmd("sleep 1; " .. real_external_active .. " && omarchy-hyprland-monitor-internal off")
end

local function laptop_on_when_undocked()
  hl.exec_cmd("sleep 1; " .. real_external_active .. " || omarchy-hyprland-monitor-internal on")
end

hl.on("monitor.added", laptop_off_when_docked)
hl.on("monitor.removed", laptop_on_when_undocked)
hl.on("hyprland.start", laptop_off_when_docked)
