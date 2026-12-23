-- Change the default Omarchy look'n'feel.

-- https://wiki.hypr.land/Configuring/Basics/Variables/#general
-- hl.config({
--   general = {
--     -- No gaps between windows or borders.
--     gaps_in = 0,
--     gaps_out = 0,
--     border_size = 0,
--
--     -- Change to niri-like side-scrolling layout.
--     layout = "scrolling",
--   },
-- })

-- https://wiki.hypr.land/Configuring/Basics/Variables/#decoration
-- hl.config({
--   decoration = {
--     -- Use round window corners.
--     rounding = 8,
--
--     -- Dim unfocused windows (0.0 = no dim, 1.0 = fully dimmed).
--     dim_inactive = true,
--     dim_strength = 0.15,
--   },
-- })

-- https://wiki.hypr.land/Configuring/Basics/Variables/#animations
-- hl.config({
--   animations = {
--     -- Disable all animations.
--     enabled = false,
--   },
-- })

-- https://wiki.hypr.land/Configuring/Basics/Variables/#layout
-- hl.config({
--   layout = {
--     -- Avoid overly wide single-window layouts on wide screens.
--     single_window_aspect_ratio = { 1, 1 },
--   },
-- })

-- https://wiki.hypr.land/Configuring/Layouts/Scrolling-Layout/
-- hl.config({
--   scrolling = {
--     -- See only one column per screen instead of two.
--     column_width = 0.97,
--   },
-- })

-- Soft, frosted look. Window edges come from depth.lua (a recessed inset with
-- a lit lower lip) rather than a coloured border, so the sway-era "no borders"
-- feel survives; turn depth off there and border_size goes back to 0.
hl.config({
  general = {
    gaps_in = 8,
    gaps_out = 16,
  },
  -- The Omarchy shell takes its panel corner radius from this rounding too.
  decoration = {
    rounding = 14,
    rounding_power = 2.0,
    blur = {
      enabled = true,
      size = 6,
      passes = 2,
      xray = false,
      noise = 0.03,
      contrast = 0.9,
      brightness = 1.1,
      vibrancy = 0.08,
      -- Also frost xdg popups (tray menus and other bar flyouts). Only the
      -- painted card blurs; its shadow stays clear.
      popups = true,
      popups_ignorealpha = 0.5,
    },
    shadow = {
      enabled = true,
      range = 20,
      render_power = 3,
      color = "rgba(00000033)",
    },
  },
  group = {
    groupbar = {
      gradient_rounding = 10,
    },
  },
})

-- macOS-style motion: shorter than Omarchy's defaults, a quick start and a soft
-- landing. Speeds are tenths of a second (2.8 = 280 ms).
hl.curve("softEase", { type = "bezier", points = { { 0.25, 1 }, { 0.5, 1 } } })
hl.curve("softExit", { type = "bezier", points = { { 0.3, 0 }, { 0.8, 0.15 } } })
local move = 2.8 -- window moves and workspace slides, kept matched

hl.animation({ leaf = "windows", enabled = true, speed = move, bezier = "softEase" })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 2.2, bezier = "softEase", style = "popin 92%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.4, bezier = "softExit", style = "popin 95%" })
hl.animation({ leaf = "fadeIn", enabled = true, speed = 1.8, bezier = "softEase" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 1.3, bezier = "softExit" })
hl.animation({ leaf = "fade", enabled = true, speed = 2.0, bezier = "softEase" })
hl.animation({ leaf = "border", enabled = true, speed = 2.5, bezier = "softEase" })
hl.animation({ leaf = "layersIn", enabled = true, speed = 2.0, bezier = "softEase", style = "fade" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 1.3, bezier = "softExit", style = "fade" })
hl.animation({ leaf = "fadeLayersIn", enabled = true, speed = 1.6, bezier = "softEase" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 1.1, bezier = "softExit" })
-- Workspaces slide vertically to match the left-hand bar, where they are listed
-- top to bottom: a higher-numbered workspace comes up from below.
hl.animation({ leaf = "workspaces", enabled = true, speed = move, bezier = "softEase", style = "slidevert" })

-- Frosted shell. ~/.config/omarchy/shell.toml makes the bar and the shell's
-- cards translucent (alpha >= 0.75); these rules blur what shows through.
-- ignore_alpha sits below the card fills and above the scrims and drop shadows
-- (<= 0.5), so only the cards frost, not a halo of wallpaper around them.
hl.layer_rule({
  name = "frosted-bar",
  match = { namespace = "^omarchy-bar$" },
  blur = true,
  ignore_alpha = 0.4,
})
hl.layer_rule({
  name = "frosted-surfaces",
  match = { namespace = "^omarchy-(menu|notifications|osd|polkit|clipboard|emojis|reminders|keyboard-panel|network-qr)$" },
  blur = true,
  ignore_alpha = 0.5,
})

-- Recessed windows: an inset shadow and a lit lower lip that follow the theme.
require("hypr.depth")

-- On an external display, keep a lone window at 4:3 in the middle with margins
-- either side, like sway's single-window side gaps (smart_gaps inverse_outer +
-- gaps horizontal 500). The laptop screen on its own keeps full width.
-- Re-checked on hotplug, since the laptop screen is switched off when docked.
local function apply_single_window_ratio()
  local docked = false
  for _, monitor in ipairs(hl.get_monitors()) do
    -- FALLBACK is Hyprland's placeholder while no real display is active.
    if not monitor.name:match("^eDP") and monitor.name ~= "FALLBACK" then docked = true end
  end
  hl.config({ layout = { single_window_aspect_ratio = docked and { 4, 3 } or { 0, 0 } } })
end
apply_single_window_ratio()
hl.on("monitor.added", apply_single_window_ratio)
hl.on("monitor.removed", apply_single_window_ratio)

-- Opt another application in to Omarchy's standard transparency.
-- Find its class with: hyprctl clients
-- o.transparent_window("my-app")
-- o.transparent_window("my-app", "0.9 0.85") -- Custom active/inactive opacity.
