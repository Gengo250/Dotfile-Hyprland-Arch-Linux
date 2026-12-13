-- Migracao fiel da configuracao Hyprland do usuario para Lua.
-- Fonte preservada: ~/.config/hypr/hyprland.conf
-- require("myColors") -- equivalente ao antigo source comentado.

----------------
--- MONITORES ---
----------------

hl.monitor({
	output = "eDP-1",
	mode = "1920x1080@60",
	position = "0x0",
	scale = 1,
})

-- Monitor externo YUK/REALTEK. Usa o timing exato validado do EDID.
hl.monitor({
	output = "desc:YUK REALTEK demoset-1",
	mode = "1920x1080@120.003",
	position = "1920x0",
	scale = 1,
	bitdepth = 8,
	cm = "srgb",
})

-- Monitor externo ultrawide antigo. A descricao evita conflito no HDMI-A-1.
hl.monitor({
	output = "desc:IPS",
	mode = "3440x1440@100",
	position = "1920x0",
	scale = 1,
})

-- Fallback para qualquer monitor extra.
hl.monitor({
	output = "",
	mode = "preferred",
	position = "auto",
	scale = 1,
})

-----------------
--- AUTOSTART  ---
-----------------

hl.on("hyprland.start", function()
	hl.exec_cmd("hyprpaper")
	hl.exec_cmd("~/.config/eww/scripts/open-bars.sh --watch")
	hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP")
	-- hl.exec_cmd("hypridle")
end)

------------------------
--- VARIAVEIS DE AMBIENTE
------------------------

-- hl.env("XCURSOR_SIZE", "24")
-- hl.env("XCURSOR_THEME", "MokouX")
hl.env("HYPRCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_THEME", "NotwaitaBlack")
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")
hl.env("XDG_SESSION_DESKTOP", "Hyprland")

----------------------
--- APARENCIA E LAYOUT
----------------------

hl.config({
	general = {
		gaps_in = 5,
		gaps_out = 8,
		border_size = 0,
		col = {
			active_border = "rgba(33ccffee)",
			inactive_border = "rgba(595959aa)",
		},
		resize_on_border = false,
		allow_tearing = false,
		layout = "dwindle",
	},

	decoration = {
		rounding = 14,
		active_opacity = 1.0,
		inactive_opacity = 0.95,
		blur = {
			enabled = true,
			contrast = 1.18,
			brightness = 0.9,
			noise = 0.03,
			size = 3,
			passes = 1,
			new_optimizations = true,
			ignore_opacity = true,
			vibrancy = 0.22,
			xray = false,
		},
		shadow = {
			enabled = false,
			sharp = false,
		},
	},

	animations = {
		enabled = true,
	},

	dwindle = {
		-- pseudotile = true,
		preserve_split = true,
	},

	master = {
		new_status = "master",
	},

	misc = {
		force_default_wallpaper = -1,
		disable_hyprland_logo = true,
	},

	input = {
		kb_layout = "br",
		kb_variant = "abnt2",
		kb_model = "",
		kb_options = "",
		kb_rules = "",
		follow_mouse = 1,
		sensitivity = 0.45,
		accel_profile = "flat",
		touchpad = {
			natural_scroll = true,
		},
	},
})

hl.curve("myBezier", {
	type = "bezier",
	points = {
		{ 0.05, 0.8 },
		{ 0.1, 1 },
	},
})

hl.animation({ leaf = "windows", enabled = true, speed = 6, bezier = "myBezier" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 7, bezier = "default", style = "popin 90%" })
hl.animation({ leaf = "fade", enabled = true, speed = 7, bezier = "default" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 6, bezier = "default", style = "slide" })

hl.device({
	name = "epic-mouse-v1",
	sensitivity = -0.5,
})

-- AULA F75 Pro ANSI pelo receptor 2.4 GHz (3554:fa09).
-- US Internacional: simbolos nas posicoes impressas, acentos e Alt direito + , para ç.
-- O teclado interno continua usando br/abnt2 definido no bloco input.
for _, keyboard in ipairs({
	"compx-2.4g-wireless-receiver",
	"compx-2.4g-wireless-receiver-keyboard",
}) do
	hl.device({
		name = keyboard,
		kb_layout = "us",
		kb_variant = "intl",
		kb_model = "pc104",
	})
end

-- O bloco gestures do arquivo anterior estava vazio e, por isso, nao gera
-- nenhuma chamada hl.gesture ativa nesta migracao.

---------------------------
--- JANELAS E WORKSPACES ---
---------------------------

-- Kitty transparente com blur do compositor.
hl.window_rule({ match = { class = "kitty" }, no_blur = true })
-- Obsidian com transparencia equivalente ao Kitty.
hl.window_rule({ match = { class = "obsidian" }, no_blur = false })
hl.window_rule({
	match = { class = "obsidian" },
	opacity = "0.92 override 0.88 override",
})

-- Regras de layer que estavam guardadas, mas desativadas no legado:
-- hl.layer_rule({ match = { namespace = "gtk-layer-shell" }, blur = true })

-- VS Code com vidro transparente, sem blur.
hl.window_rule({ match = { class = "code" }, no_blur = true })
hl.window_rule({
	match = { class = "code" },
	opacity = "0.92 override 0.88 override",
})

-- Discord no mesmo tom de transparencia do Obsidian e do VS Code.
hl.window_rule({ match = { class = "discord" }, no_blur = true })
hl.window_rule({
	match = { class = "discord" },
	opacity = "0.92 override 0.88 override",
})

-- Google Chrome no mesmo tom de transparencia do VS Code e do Discord.
hl.window_rule({ match = { class = "google-chrome" }, no_blur = true })
hl.window_rule({
	match = { class = "google-chrome" },
	opacity = "0.92 override 0.88 override",
})

-- Pomotroid flutuante, centralizado e transparente.
hl.window_rule({ match = { class = "pomotroid" }, float = true })
hl.window_rule({ match = { class = "pomotroid" }, center = true })
hl.window_rule({ match = { class = "pomotroid" }, size = { 244, 240 } })
hl.window_rule({
	match = { class = "pomotroid" },
	opacity = "0.30 override 0.30 override",
})

-- Ignora pedidos de maximizacao enviados por aplicativos.
hl.window_rule({ match = { class = ".*" }, suppress_event = "maximize" })

-- Mantem os atalhos em modulo separado, como na configuracao anterior.
require("keybinds")
