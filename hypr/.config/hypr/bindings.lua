-- Keep only your personal keybinding overrides here. Add new bindings or
-- unbind defaults before replacing them.

-- See current bindings and descriptions:
--   omarchy menu keybindings --print

-- To disable every Omarchy default binding, set this in
-- ~/.config/hypr/hyprland.lua before require("default.hypr.omarchy"), then add
-- only the bindings you want below:
--   omarchy_default_bindings = false

-- To disable all preinstalled app/webapp bindings, set:
--   omarchy_preinstalled_bindings = false

-- Add a new binding.
-- o.bind("SUPER + SHIFT + R", "SSH", "alacritty -e ssh your-server")

-- Change an existing binding by unbinding it first, then binding the key again.
-- This example changes SUPER+SPACE from the launcher to the Omarchy root menu.
-- hl.unbind("SUPER + SPACE")
-- o.bind("SUPER + SPACE", "Omarchy menu", "omarchy-menu toggle root")

-- Disable a default binding without replacing it.
-- hl.unbind("SUPER + SHIFT + B")

-- Logitech MX Keys examples:
-- o.bind("SUPER + SHIFT + S", nil, "omarchy-capture-screenshot")
-- o.bind("SUPER + H", nil, "voxtype record toggle")
-- o.bind("SUPER + PERIOD", nil, "omarchy-shell shell toggle omarchy.emojis")

-- ---------------------------------------------------------------------------
-- Carried over from the old sway config (~/.dotfiles/sway).
-- ---------------------------------------------------------------------------

-- Vim-style focus. J/K/L were: toggle split, keybindings, workspace layout —
-- those move to SUPER+E, SUPER+F1 and SUPER+ALT+L below.
hl.unbind("SUPER + J")
hl.unbind("SUPER + K")
hl.unbind("SUPER + L")
o.bind("SUPER + H", "Focus on left window", hl.dsp.focus({ direction = "l" }))
o.bind("SUPER + J", "Focus on below window", hl.dsp.focus({ direction = "d" }))
o.bind("SUPER + K", "Focus on above window", hl.dsp.focus({ direction = "u" }))
o.bind("SUPER + L", "Focus on right window", hl.dsp.focus({ direction = "r" }))
o.bind("SUPER + E", "Toggle window split", hl.dsp.layout("togglesplit"))
o.bind("SUPER + F1", "Keybindings", "omarchy-menu-keybindings")
o.bind("SUPER + ALT + L", "Toggle workspace layout", "omarchy-hyprland-workspace-layout-toggle")

-- Vim-style window moves (all free in Omarchy).
o.bind("SUPER + SHIFT + H", "Swap window to the left", hl.dsp.window.swap({ direction = "l" }))
o.bind("SUPER + SHIFT + J", "Swap window down", hl.dsp.window.swap({ direction = "d" }))
o.bind("SUPER + SHIFT + K", "Swap window up", hl.dsp.window.swap({ direction = "u" }))
o.bind("SUPER + SHIFT + L", "Swap window to the right", hl.dsp.window.swap({ direction = "r" }))

-- Workspaces: SUPER+TAB was "next workspace"; M/N take over next/prev.
hl.unbind("SUPER + TAB")
o.bind("SUPER + TAB", "Former workspace", hl.dsp.focus({ workspace = "previous" }))
o.bind("SUPER + M", "Next workspace", hl.dsp.focus({ workspace = "e+1" }))
o.bind("SUPER + N", "Previous workspace", hl.dsp.focus({ workspace = "e-1" }))

-- Scratchpad on minus. These were the expand-left / shrink-up resizes; the
-- ALT and CTRL minus variants still resize.
hl.unbind("SUPER + code:20")
hl.unbind("SUPER + SHIFT + code:20")
o.bind("SUPER + code:20", "Toggle scratchpad", hl.dsp.workspace.toggle_special("scratchpad"))
o.bind("SUPER + SHIFT + code:20", "Move window to scratchpad", hl.dsp.window.move({ workspace = "special:scratchpad", follow = false }))

-- Close and lock (both free; SUPER+W and SUPER+CTRL+L still work).
o.bind("SUPER + SHIFT + Q", "Close window", hl.dsp.window.close())
o.bind("SUPER + SHIFT + ESCAPE", "Lock system", "omarchy-system-lock")

-- Region screenshot to clipboard (was: pseudo window).
hl.unbind("SUPER + P")
o.bind("SUPER + P", "Screenshot region to clipboard", "omarchy-capture-screenshot region copy")

-- Notification history (was: editor).
hl.unbind("SUPER + SHIFT + N")
o.bind("SUPER + SHIFT + N", "Open notification history", "omarchy-shell notifications showHistory")

-- Remote dev VPS (replaces the browser binding). Runs ssh directly so no
-- local bash starts, which keeps the .bashrc herdr/tmux auto-attach out of it;
-- tmux runs on the VPS instead. It stays tmux: herdr is packaged for Omarchy
-- only and the VPS (server profile) doesn't have it.
hl.unbind("SUPER + SHIFT + RETURN")
o.bind("SUPER + SHIFT + RETURN", "Terminal on lewis-dev", "omarchy-launch-terminal ssh -t lewis-dev tmux new-session -A -s main")

-- Switch the focused herdr window to another machine (Local or a saved SSH
-- machine). A desktop key rather than a herdr one so it works whichever
-- machine the window is showing; see herdr-machine-picker.
o.bind("SUPER + ALT + M", "herdr: switch machine", "~/.local/bin/scripts/herdr-machine-picker")

-- Dictation keys from before Alt + Space and Right Alt became the defaults.
-- Remove these lines to give the keys back to applications.
if o.dictation_installed and o.dictation_installed() then
  o.bind("SUPER + CTRL + X", "Toggle dictation", "omarchy-dictation toggle")
  o.bind_hold("F9", "Start dictation (push-to-talk)", "omarchy-dictation start", "Stop dictation (push-to-talk)", "omarchy-dictation stop")
end
