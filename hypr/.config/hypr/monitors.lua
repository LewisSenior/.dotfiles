-- Scale, resolution and arrangement are set from the monitor panel in the top
-- bar, as are refresh rate and rotation, and saved for each monitor in
-- ~/.local/state/omarchy/monitors/settings. This file is for what the panel
-- doesn't cover, and it loads after Omarchy's defaults. A choice made in the
-- panel still wins for that monitor, unless the panel's choices are switched
-- off below.
--
-- See https://wiki.hypr.land/Configuring/Basics/Monitors/
-- List current monitors and supported resolutions with: hyprctl monitors all

-- Ignore the monitor panel's saved choices, so this file alone sets every
-- monitor, such as to keep the same setup in your dotfiles across machines.
-- The panel's changes then last only until Hyprland reloads. With the panel
-- off, match a monitor by its description rather than the port it's in:
-- hl.monitor({ output = "desc:Dell Inc. DELL U2723QE", mode = "preferred", position = "auto", scale = 1.5 })
-- omarchy_monitor_panel_settings = false

-- Scale every monitor without a choice of its own (Omarchy picks "auto").
-- hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1.6 })

-- GTK and XWayland scale, a whole number (Omarchy sets 2 until a scale is
-- chosen in the panel, then follows the lowest monitor scale).
-- hl.env("GDK_SCALE", "1")

-- Keep a monitor off, such as the phantom output an Apple 6K XDR can show.
-- hl.monitor({ output = "DP-3", disabled = true })

-- Run a mode the panel doesn't offer: a resolution below 1080p or of another
-- shape, a fast rate at a resolution other than the current one, or a scale
-- outside its presets.
-- hl.monitor({ output = "DP-2", mode = "2560x1440@144", position = "auto", scale = 1.5 })

-- 10-bit color.
-- hl.monitor({ output = "DP-2", mode = "preferred", position = "auto", scale = 1, bitdepth = 10 })

-- Variable refresh rate (0 = off, 1 = always, 2 = fullscreen only, 3 = fullscreen games/video).
-- hl.config({ misc = { vrr = 2 } })

-- Kept from your earlier monitors.lua, which is saved as monitors.lua.bak.1797548495.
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
