-------------------
--- MEUS PROGRAMAS
-------------------

local terminal = "kitty"
local fileManager = "~/scripts/open_yazi.sh"
local menu = "rofi -show drun"
local browser = "zen-browser"
local mainMod = "SUPER"

-- As variaveis fileManager e browser sao mantidas mesmo quando os binds atuais
-- usam comandos explicitos, preservando as escolhas da configuracao anterior.

-----------------
--- APLICATIVOS
-----------------

hl.bind(mainMod .. " + RETURN", hl.dsp.exec_cmd("kitty"))
hl.bind(mainMod .. " + SHIFT + RETURN", hl.dsp.exec_cmd(terminal .. " tmux", {
    float = true,
    size = { 700, 600 },
}))
hl.bind(mainMod .. " + Q", hl.dsp.window.close())
hl.bind(mainMod .. " + M", hl.dsp.exec_cmd("sh ~/scripts/open_yazi.sh"))
hl.bind(mainMod .. " + SHIFT + M", hl.dsp.exec_cmd("sh ~/scripts/open_yazi.sh", {
    float = true,
    size = { 525, 260 },
}))
hl.bind(mainMod .. " + V", hl.dsp.window.float({ action = "toggle" }))
-- No Hyprland 0.56.1, center() ja usa logicalBoxMinusReserved().
hl.bind(mainMod .. " + SHIFT + F", hl.dsp.window.center())
hl.bind(mainMod .. " + SPACE", hl.dsp.exec_cmd(menu))
hl.bind(mainMod .. " + P", hl.dsp.exec_cmd("sh ~/scripts/power_management.sh"))
-- hl.bind(mainMod .. " + J", hl.dsp.layout("togglesplit"))
hl.bind(mainMod .. " + R", hl.dsp.exec_cmd("sh ~/scripts/launch.sh"))
hl.bind(mainMod .. " + A", hl.dsp.exec_cmd("sh ~/scripts/hyprpaper_reload.sh"))
hl.bind(mainMod .. " + B", hl.dsp.exec_cmd("zen-browser"))
hl.bind(mainMod .. " + ALT + F", hl.dsp.window.fullscreen({ action = "toggle" }))
hl.bind(mainMod .. " + SHIFT + W", hl.dsp.exec_cmd("sh ~/scripts/select_wallpaper.sh"))
hl.bind(mainMod .. " + J", hl.dsp.exec_cmd("/home/gengo/scripts/select_live_wallpaper.sh"))
hl.bind(mainMod .. " + H", hl.dsp.exec_cmd("sh ~/scripts/launch_widgets.sh"))
hl.bind(mainMod .. " + E", hl.dsp.exec_cmd("nautilus --new-window"))
hl.bind(mainMod .. " + C", hl.dsp.exec_cmd("code"))
hl.bind(mainMod .. " + SHIFT + C", hl.dsp.exec_cmd("kitty -e zsh -lc 'cd /home/gengo && exec codex'"))
hl.bind(mainMod .. " + N", hl.dsp.exec_cmd("kitty -e nvim"))
hl.bind(mainMod .. " + SHIFT + A", hl.dsp.exec_cmd("arduino-ide"))
hl.bind(mainMod .. " + S", hl.dsp.exec_cmd("spotify"))
hl.bind(mainMod .. " + T", hl.dsp.exec_cmd("telegram-desktop"))
hl.bind(mainMod .. " + D", hl.dsp.exec_cmd("discord"))
hl.bind(mainMod .. " + O", hl.dsp.exec_cmd("/home/gengo/.local/bin/obsidian-pdf-fixed"))
hl.bind(mainMod .. " + G", hl.dsp.exec_cmd("gnome-boxes"))
hl.bind(mainMod .. " + X", hl.dsp.exec_cmd("idea"))
hl.bind(mainMod .. " + Z", hl.dsp.exec_cmd("android-studio"))
hl.bind(mainMod .. " + F", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))

-----------------
--- SCREENSHOT
-----------------

hl.bind(mainMod .. " + PRINT", hl.dsp.exec_cmd("hyprshot -m output"))
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.exec_cmd("hyprshot -m region"))

-----------------
--- FOCO E JANELAS
-----------------

hl.bind("ALT + h", hl.dsp.focus({ direction = "left" }))
hl.bind("ALT + l", hl.dsp.focus({ direction = "right" }))
hl.bind("ALT + k", hl.dsp.focus({ direction = "up" }))
hl.bind("ALT + j", hl.dsp.focus({ direction = "down" }))

hl.bind("ALT + SHIFT + h", hl.dsp.window.move({ direction = "left" }))
hl.bind("ALT + SHIFT + l", hl.dsp.window.move({ direction = "right" }))
hl.bind("ALT + SHIFT + k", hl.dsp.window.move({ direction = "up" }))
hl.bind("ALT + SHIFT + j", hl.dsp.window.move({ direction = "down" }))

hl.bind(mainMod .. " + ALT + h", hl.dsp.window.resize({ x = -40, y = 0, relative = true }))
hl.bind(mainMod .. " + ALT + l", hl.dsp.window.resize({ x = 40, y = 0, relative = true }))
hl.bind(mainMod .. " + ALT + k", hl.dsp.window.resize({ x = 0, y = -40, relative = true }))
hl.bind(mainMod .. " + ALT + j", hl.dsp.window.resize({ x = 0, y = 40, relative = true }))

hl.bind(mainMod .. " + CTRL + h", hl.dsp.window.move({ x = -40, y = 0, relative = true }), { repeating = true })
hl.bind(mainMod .. " + CTRL + l", hl.dsp.window.move({ x = 40, y = 0, relative = true }), { repeating = true })
hl.bind(mainMod .. " + CTRL + k", hl.dsp.window.move({ x = 0, y = -40, relative = true }), { repeating = true })
hl.bind(mainMod .. " + CTRL + j", hl.dsp.window.move({ x = 0, y = 40, relative = true }), { repeating = true })

-----------------
--- AUDIO E BRILHO
-----------------

hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("pactl set-sink-volume @DEFAULT_SINK@ +5% && ~/.config/eww/scripts/show-volume-popup.sh"))
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("pactl set-sink-volume @DEFAULT_SINK@ -5% && ~/.config/eww/scripts/show-volume-popup.sh"))
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("pactl set-sink-mute @DEFAULT_SINK@ toggle && ~/.config/eww/scripts/show-volume-popup.sh"))
-- Duplicidade historica mantida: a mesma tecla tambem executa pamixer -t.
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("pamixer -t"))

hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("brightnessctl set +5% && ~/.config/eww/scripts/show-brightness-popup.sh"))
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl set 5%- && ~/.config/eww/scripts/show-brightness-popup.sh"))

-----------------
--- WORKSPACES
-----------------

hl.bind(mainMod .. " + TAB", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + SHIFT + TAB", hl.dsp.focus({ workspace = "e-1" }))

for i = 1, 10 do
    local key = i % 10
    hl.bind(mainMod .. " + " .. key, hl.dsp.focus({ workspace = i }))
    hl.bind(mainMod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i, follow = true }))
end

-- Scratchpad / workspace especial.
-- Alternativa antiga guardada: SUPER + grave / SUPER + SHIFT + grave em
-- special:magic.
hl.bind(mainMod .. " + U", hl.dsp.workspace.toggle_special("scratchpad"))
hl.bind(mainMod .. " + SHIFT + U", hl.dsp.window.move({ workspace = "special:scratchpad", follow = true }))
hl.bind(mainMod .. " + CTRL + U", hl.dsp.window.move({ workspace = "+0", follow = true }))

-----------------
--- TROCA E GRUPOS
-----------------

hl.bind(mainMod .. " + SHIFT + left", hl.dsp.window.swap({ direction = "left" }))
hl.bind(mainMod .. " + SHIFT + right", hl.dsp.window.swap({ direction = "right" }))
hl.bind(mainMod .. " + SHIFT + up", hl.dsp.window.swap({ direction = "up" }))
hl.bind(mainMod .. " + SHIFT + down", hl.dsp.window.swap({ direction = "down" }))

hl.bind(mainMod .. " + W", hl.dsp.group.toggle())
hl.bind(mainMod .. " + ALT + left", hl.dsp.group.prev())
hl.bind(mainMod .. " + ALT + right", hl.dsp.group.next())
hl.bind(mainMod .. " + ALT + W", hl.dsp.window.move({ out_of_group = true }))

-----------------
--- MOUSE
-----------------

hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + mouse_up", hl.dsp.focus({ workspace = "e-1" }))
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Botoes laterais contextuais: buffers no Neovim e abas nos demais apps.
local function mouse_tab_or_buffer(previous)
    return function()
        local window = hl.get_active_window()
        if window == nil then
            return { ok = false }
        end

        local class = (window.class or ""):lower()
        local title = (window.title or ""):lower()
        local is_neovim = class == "kitty" and (title == "nvim" or title:match("^nvim%s") ~= nil)

        if is_neovim then
            return hl.dispatch(hl.dsp.send_shortcut({
                mods = "SHIFT",
                key = previous and "H" or "L",
                window = window,
            }))
        end

        return hl.dispatch(hl.dsp.send_shortcut({
            mods = previous and "CTRL SHIFT" or "CTRL",
            key = "TAB",
            window = window,
        }))
    end
end

hl.bind("mouse:275", mouse_tab_or_buffer(true), {
    description = "Buffer ou aba anterior",
})
hl.bind("mouse:276", mouse_tab_or_buffer(false), {
    description = "Proximo buffer ou aba",
})
