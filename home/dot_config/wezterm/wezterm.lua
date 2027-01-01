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
	-- Open "Ubuntu" if it exists, otherwise the newest "Ubuntu-XX.YY"
	local best
	for _, domain in ipairs(wezterm.default_wsl_domains()) do
		local name = domain.name
		if name == "WSL:Ubuntu" then
			best = name
			break
		elseif name:find("^WSL:Ubuntu%-%d") and (not best or name > best) then
			best = name
		end
	end
	if best then
		config.default_domain = best
	end
end

return config
