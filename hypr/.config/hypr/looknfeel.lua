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

-- No window borders, as in the old sway config (default_border none).
hl.config({
  general = {
    border_size = 0,
  },
})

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
