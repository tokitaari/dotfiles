local wezterm = require("wezterm")
local config = wezterm.config_builder()

config.font = wezterm.font_with_fallback({ "JetBrainsMono Nerd Font", "JetBrains Mono" })
config.font_size = wezterm.target_triple:find("darwin") and 14.0 or 11.0
config.color_scheme = "Tokyo Night"
config.hide_tab_bar_if_only_one_tab = true
config.scrollback_lines = 20000
-- Lets DiffBandit draw its connector lines as graphics
config.enable_kitty_graphics = true

if wezterm.target_triple:find("windows") then
	config.default_domain = "WSL:Ubuntu"
end

return config
