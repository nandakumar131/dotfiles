-- Rex config, ported from config/tmux/tmux.conf.
-- Lives at ~/.config/rex/init.lua (linked by lib/link.sh).
-- Apply edits with `rex config reload`; check them with `rex config check`
-- and `rex keymap` (shows every binding and the file:line that set it).
--
-- Rex has no tmux-style "prefix" setting. A prefix is just a key sequence:
-- "ctrl+b>c" means press Ctrl-b, release, press c.

local PREFIX = "ctrl+b>"
local function p(key) return PREFIX .. key end

-- ==============================================================================
-- Prefix passthrough: Ctrl-b Ctrl-b sends a literal Ctrl-b (nvim, readline)
-- ==============================================================================
rex.bind(p("ctrl+b"), "pane.send_key", { key = "ctrl+b" })

-- ==============================================================================
-- Splits: <prefix> \ and -   (tmux: split-window -h / -v)
-- ==============================================================================
rex.bind(p("\\"), "pane.split", { direction = "right" })
rex.bind(p("-"), "pane.split", { direction = "down" })

-- ==============================================================================
-- Pane navigation: <prefix> h/j/k/l, resize: <prefix> H/J/K/L
-- NOTE: unlike tmux, there is no "is vim running?" passthrough here. Rex
-- handles the sequence itself, so Neovim never sees <C-b>h. Use <C-w>hjkl
-- for Neovim splits (see config/nvim/lua/config/keymaps.lua).
-- ==============================================================================
rex.bind(p("h"), "pane.focus", { direction = "left" })
rex.bind(p("j"), "pane.focus", { direction = "down" })
rex.bind(p("k"), "pane.focus", { direction = "up" })
rex.bind(p("l"), "pane.focus", { direction = "right" })

rex.bind(p("shift+h"), "pane.resize", { direction = "left", amount = 5 })
rex.bind(p("shift+j"), "pane.resize", { direction = "down", amount = 5 })
rex.bind(p("shift+k"), "pane.resize", { direction = "up", amount = 5 })
rex.bind(p("shift+l"), "pane.resize", { direction = "right", amount = 5 })

-- tmux's `bind -r` (repeatable) equivalent: a key mode. <prefix> R enters it,
-- then hjkl resize repeatedly until Escape.
rex.mode("resize", { exclusive = true })
rex.bind(p("shift+r"), "client.mode.enter", { name = "resize" })
rex.bind("resize/h", "pane.resize", { direction = "left", amount = 5 })
rex.bind("resize/j", "pane.resize", { direction = "down", amount = 5 })
rex.bind("resize/k", "pane.resize", { direction = "up", amount = 5 })
rex.bind("resize/l", "pane.resize", { direction = "right", amount = 5 })
rex.bind("resize/=", "pane.balance")
rex.bind("resize/escape", "client.mode.exit")
rex.bind("resize/enter", "client.mode.exit")

-- ==============================================================================
-- tmux built-ins you use (see lib/docs/cheatsheet.md)
-- Rex "window" = tmux window = a tab. Rex "block" = tmux pane.
-- ==============================================================================
rex.bind(p("c"), "client.tab.new")            -- new window
rex.bind(p("n"), "client.tab.next")
rex.bind(p("p"), "client.tab.previous")
rex.bind(p(","), "client.tab.rename")         -- rename window
rex.bind(p("shift+4"), "session.rename")      -- $ rename session
rex.bind(p("z"), "pane.zoom")
rex.bind(p("x"), "client.close")              -- kill pane
rex.bind(p("shift+7"), "client.tab.close")    -- & kill window
rex.bind(p("s"), "session.switch")            -- session/window tree -> picker
rex.bind("cmd+o", "pane.view_activity")
rex.bind(p("["), "pane.copy_mode.enter")      -- copy mode (vi keys by default)
-- <prefix> 1..9: jump to window. Check `rex actions -C <client>` if the index
-- turns out to be 0-based on your build and shift these by one.
for i = 1, 9 do
  rex.bind(p(tostring(i)), "client.tab.goto", { index = i })
end
-- "d" (detach) has no equivalent: sessions live on the Rex server, so just
-- close the app/window and everything keeps running.

-- ==============================================================================
-- Popups (tmux display-popup) -> Rex floating layers
-- ==============================================================================
local HOME = os.getenv("HOME") or "~"

-- Popups run in a shell with a minimal environment, so find `rex` explicitly.
local REX = '"$(command -v rex || echo "' .. HOME
  .. '/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex")"'

-- Open `cmd` (a shell string) in a centred floating layer; it closes when the
-- command exits. Rex doesn't expose a pane's cwd, so zshrc records it per pane
-- in ~/.cache/rex/cwd.<block id> and the popup cds there first.
-- `origin` is the pane the popup was opened from (ctx.block_id).
local function popup(cmd, bounds, origin, restore_on_success)
  if origin then
    local id = tostring(origin):gsub("^block:", "")
    cmd = 'cd "$(cat "$HOME/.cache/rex/cwd.' .. id .. '" 2>/dev/null)" 2>/dev/null; ' .. cmd
    local restore = REX .. ' focus "' .. origin .. '" >/dev/null 2>&1'
    if restore_on_success == false then
      restore = 'if [ "$?" -ne 0 ]; then ' .. restore .. '; fi'
    end
    cmd = "trap '" .. restore .. "' EXIT; " .. cmd
  end
  rex.session.new_layer{
    bounds = bounds or { 0.05, 0.075, 0.9, 0.85 },
    focus = true,
    layout = rex.layout.block{
      flavor = "com.superlogical.terminal.shell",
      options = { command = { "zsh", "-lc", cmd }, shell = "none" },
    },
  }
end

-- <prefix> g : lazygit
rex.bind(p("g"), function(ctx)
  popup("direnv exec . lazygit --use-config-file " .. HOME .. "/.config/lazygit/config.yml",
    nil, ctx.block_id)
  return true
end)

-- <prefix> t : project picker (the `sesh` replacement). Opens or creates a
-- session per project or local Git worktree. Enter opens Rex; Alt-Enter
-- also opens the selected local folder in Zed (see bin/rex-project).
rex.bind(p("t"), function(ctx)
  popup(HOME .. "/.dotfiles/bin/rex-project", { 0.1, 0.14, 0.8, 0.72 }, ctx.block_id, false)
  return true
end)

-- <prefix> / : cheatsheet
rex.bind(p("/"), function(ctx)
  popup("zsh " .. HOME .. "/.dotfiles/lib/cheatsheet.sh")
  return true
end)

-- <prefix> Space : launcher. Pick a saved command, then type it into the pane
-- you came from (the popup's own block id differs, so we capture ctx.block_id).
rex.bind(p("space"), function(ctx)
  local target = ctx.block_id
  -- `rex send` adds no newline, so press Enter separately. If sending fails the
  -- popup stays open for a few seconds so the error is visible.
  popup(
    'cmd=$(' .. HOME .. '/.dotfiles/bin/launcher); '
      .. 'if [ -n "$cmd" ]; then '
      .. REX .. ' send -b "' .. target .. '" "$cmd" && '
      .. REX .. ' send-key -b "' .. target .. '" enter '
      .. '|| sleep 5; fi',
    { 0.2, 0.2, 0.6, 0.5 },
    target
  )
  return true
end)

-- Hints: the Alacritty hints (config/alacritty/alacritty.toml), via bin/rex-hint.
-- A floating layer is opened exactly over the focused pane and redraws its screen
-- with a label on every URL, Jira key, PagerDuty incident and PR; type a label to
-- open it with bin/router (capital letter = copy). Mouse-click hints have no Rex
-- equivalent; Cmd-click still opens real hyperlinks.

-- Where `id` sits in the window, as [x, y, w, h] fractions (nil if not found).
local function find_rect(node, id)
  if type(node) ~= "table" then return nil end
  if node.block_id == id and node.rect then return node.rect end
  if node.split then
    return find_rect(node.split.before, id) or find_rect(node.split.after, id)
  end
  return nil
end

local function pane_rect(id)
  local view = rex.session.view{}
  if type(view) ~= "table" then return nil end
  for _, window in ipairs(view.windows or {}) do
    if window.zoomed_block_id == id or window.tiled_zoomed_block_id == id then
      return { 0, 0, 1, 1 }   -- a zoomed pane fills the window
    end
    for _, layer in ipairs(window.layers or {}) do
      local r = find_rect(layer.layout, id)
      if r then
        -- Floating-point sums can poke a hair past the window edge, which Rex rejects.
        local x, y = r[1], r[2]
        return { x, y, math.min(r[3], 1 - x), math.min(r[4], 1 - y) }
      end
    end
  end
  return nil
end

local function hint()
  return function(ctx)
    local cmd = HOME .. "/.dotfiles/bin/rex-hint '" .. ctx.block_id .. "'"
    popup(cmd, pane_rect(ctx.block_id) or { 0.1, 0.1, 0.8, 0.8 })
    return true
  end
end
rex.bind("ctrl+shift+o", hint())            -- URLs, Jira, incidents, PRs: same key as Alacritty

-- <prefix> ? : list the keys that can follow the prefix (tmux's `list-keys`).
-- Rex's own key-hints action; the command palette is cmd+shift+p.
rex.bind(p("shift+/"), "client.key_hints.show")

-- ==============================================================================
-- Things tmux needed config/plugins for, that Rex does itself (no config):
--   history-limit, mouse, vi copy mode, true color, hyperlinks, undercurl,
--   allow-passthrough, tmux-yank (Settings > Terminal > Selection > Copy on
--   selection), tmux-open (links open with Cmd-click), tmux-sensible,
--   catppuccin (Change Theme... in the command palette: Catppuccin Mocha),
--   status bar (Rex toolbar), renumber-windows, aggressive-resize.
-- ==============================================================================
