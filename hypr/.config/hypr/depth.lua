-- Recessed windows: each window sits slightly into the desktop. An inner shadow
-- darkens the top edge and the 1px border fades from a dark cut at the top to a
-- lit lip at the bottom, as if lit from above. Light and dark themes get their
-- own strength; the theme is read from Omarchy's current colors.toml, which
-- `omarchy theme set` rewrites before it reloads Hyprland.
--
-- Adapted from denonmaryland/omarchy-dotfiles (MIT), recessed style only.
local enabled = true
local tuning = {
  -- depth: shadow strength. soft: shadow spread (px). light: 0 shades all four
  -- sides evenly, 1 shades only the top. lip: brightness of the lower edge.
  light = { depth = 0.45, soft = 10, light = 0.3, lip = 0.5 },
  dark = { depth = 0.9, soft = 14, light = 0.3, lip = 0.64 },
}

if not enabled then
  hl.config({ general = { border_size = 0 } })
  return
end

local palette = ""
local file = io.open(os.getenv("HOME") .. "/.local/state/omarchy/current/theme/colors.toml")
if file then palette = file:read("a"); file:close() end
local function color(key)
  return palette:match("\n" .. key .. '%s*=%s*"#(%x%x%x%x%x%x)"') or palette:match("^" .. key .. '%s*=%s*"#(%x%x%x%x%x%x)"')
end
local function brightness(hex)
  return (0.2126 * tonumber(hex:sub(1, 2), 16) + 0.7152 * tonumber(hex:sub(3, 4), 16) + 0.0722 * tonumber(hex:sub(5, 6), 16)) / 255
end

-- Themes that don't declare a mode are judged by their background.
local mode = palette:match('mode%s*=%s*"(.-)"')
local bg = color("background")
local light = mode == "light" or (not mode and bg ~= nil and brightness(bg) > 0.55)
local P = light and tuning.light or tuning.dark

local function rgba(rgb, a)
  return string.format("rgba(%s%02x)", rgb, math.floor(math.max(0, math.min(1, a)) * 255 + 0.5))
end
local function grad(...) return { colors = { ... }, angle = 90 } end

-- On near-black backgrounds a black inset vanishes, so tighten the shadow and
-- tint the lip with the theme's foreground instead of pure white. Smoothstep
-- from no adjustment at brightness 0.12 to full at 0.035.
local t = not light and bg and math.max(0, math.min(1, (0.12 - brightness(bg)) / 0.085)) or 0
local night = t * t * (3 - 2 * t)
local fg = color("foreground") or "ffffff"
local channels = {}
for i = 1, 3 do
  local c = tonumber(fg:sub(i * 2 - 1, i * 2), 16)
  channels[i] = string.format("%02x", math.floor(255 + (c - 255) * night + 0.5))
end
local lip_rgb = table.concat(channels)

local shade = light and 0.45 or (0.85 + 0.1 * night)
local glint = light and 0.85 or (0.2 + 0.16 * night)
local soft = math.max(2, math.floor(P.soft * (1 - 0.35 * night) + 0.5))

local function inset(scale)
  local a = P.depth * shade * scale
  return grad(rgba("000000", a), rgba("000000", a * (1 - P.light * 0.5)), rgba("000000", a * (1 - P.light)))
end
local function edge(scale)
  local a = P.depth * shade * scale
  local lip = P.lip * glint * scale
  if night == 0 then
    return grad(rgba("000000", a * 0.85), rgba("000000", a * 0.15), rgba("ffffff", lip))
  end
  return grad(rgba("000000", a * 0.85), rgba("000000", a * (0.5 + 0.15 * night)),
              rgba("000000", a * 0.15), rgba(lip_rgb, lip * (0.5 + 0.1 * night)), rgba(lip_rgb, lip))
end

hl.config({
  general = { border_size = 1, col = { active_border = edge(1), inactive_border = edge(0.75) } },
  group = { col = { border_active = edge(1), border_inactive = edge(0.75) } },
  decoration = {
    -- The inset replaces the drop shadow set in looknfeel.lua.
    shadow = { enabled = false },
    glow = { enabled = true, range = soft, render_power = 2, color = inset(1), color_inactive = inset(0.75) },
  },
})
