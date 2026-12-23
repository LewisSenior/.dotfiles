-- Learn how to configure Hyprland: https://wiki.hypr.land/Configuring/Start/

-- Omarchy's bootstrap keeps path setup out of this user config.
dofile((os.getenv("OMARCHY_PATH") or "/usr/share/omarchy") .. "/default/hypr/bootstrap.lua")

-- Disable all Omarchy default bindings. Add your own in hypr/bindings.lua.
-- omarchy_default_bindings = false
--
-- Or disable only bindings for Omarchy's preinstalled apps/web apps while
-- keeping core window-manager bindings:
-- omarchy_preinstalled_bindings = false

-- Load Omarchy defaults.
require("default.hypr.omarchy")

-- Put your personal overrides in these files. They're loaded after Omarchy's
-- defaults so package updates can improve the defaults without rewriting your
-- ~/.config/hypr files.
require("hypr.monitors")
require("hypr.input")
require("hypr.bindings")
require("hypr.looknfeel")
require("hypr.autostart")

-- Toggle config flags dynamically.
require("default.hypr.toggles")

-- Add any other personal Hyprland configuration below.
-- o.window("qemu", { workspace = "5" })

-- 1Password lives in the scratchpad, as on sway: it doesn't take up a workspace,
-- and Super+Minus brings it up floating over whichever workspace you're on.
-- Matches the main window by its "… — 1Password" title, like the sway rule did.
o.window({ class = "com.onepassword.OnePassword", title = ".*—.*" }, {
  workspace = "special:scratchpad silent",
  float = true,
  size = { "(monitor_w*0.6)", "(monitor_h*0.7)" },
  move = { "(monitor_w*0.2)", "(monitor_h*0.15)" },
})

-- Fixed homes for the terminal and browser, as on sway, as slots on whichever
-- monitor is in use: Omarchy numbers each monitor's workspaces 1-10 in its own
-- block (laptop 1-10, LG 11-20, ...), so a plain "1"/"2" rule only matches the
-- bar's labels on the laptop. The move doesn't follow, so you stay where you
-- are, like sway's for_window ... move to workspace. Omarchy's own popup
-- terminals use other classes (org.omarchy.*, TUI.*), and Firefox's
-- picture-in-picture windows open with a different title, so neither is moved.
local homes = {
  { class = "^foot$", slot = 1 },
  { class = "^firefox$", initial_title = "^Mozilla Firefox$", slot = 2 },
}

hl.on("window.open", function(window)
  for _, home in ipairs(homes) do
    if (window.class or ""):match(home.class)
      and (not home.initial_title or (window.initial_title or ""):match(home.initial_title)) then
      local monitor = hl.get_active_monitor()
      if monitor then
        local id = o.workspaces.workspace_id(monitor, home.slot)
        hl.dispatch(hl.dsp.window.move({ workspace = tostring(id), follow = false, window = "address:" .. window.address }))
      end
      return
    end
  end
end)
