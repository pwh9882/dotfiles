-- Rex config migrated from tmux, Ghostty, WezTerm and iTerm2.
--
-- WORKAROUNDS. Parts of this file stand in for things Rex (0.1.0-preview.38,
-- server API 24) can't do yet. Each is tagged WORKAROUND(Wn) where it lives;
-- grep for the tag. Numbers are Rex Beta Discord feedback IDs (search them
-- with the superlogical community MCP). When Rex ships the feature, replace
-- the workaround with it.
--
-- W1  Korean input source. Rex matches a key by the character the layout
--     types, so with Korean on, s is ㄴ and ctrl+b>s never matches. A wrapper
--     rewrites every rex.bind key to its physical name ([KeyS]). No feedback
--     filed. Remove it if Rex matches keys by position under input methods.
-- W2  tmux bind -r. Rex has no repeat timer, so repeatable bindings also live
--     in an exclusive "repeat" mode (ctrl+b r, leave with enter or esc).
--     Feedback 1566495294747844798 (active). Use a repeat option if added.
-- W3  cmd+1-9 = session N across hosts. No built-in "go to session N"
--     (1569663751580422165, active), and session.select only finds this
--     Mac's sessions (1564771883998650438 active; 1575877407540383824
--     deferred: a host argument for session.select). So a host's session is
--     reached by queueing session.next/previous one step at a time, and from
--     a host's session the local list is read with the rex CLI, because
--     rex.server() can't reach the local server there. Replace the stepping
--     with session.select once it takes a host.
-- W4  ctrl+b s chooser. Rex's pickers (rex.ui.pick) are flat and send typed
--     keys to their filter, so a tmux choose-tree is drawn in a floating pane
--     and driven by the exclusive key mode "choose". A key mode always shows
--     a hint popup (1564056474735616010 accepted, 1572293957000630444,
--     1567958864954007572), so the mode binds as few keys as it can. When a
--     mode can hide its popup (e.g. rex.mode(name, { hints = false })), turn
--     it off and re-add arrows and digits.
-- W5  ctrl+b tab = last place, across hosts. There is no last-tab or
--     last-session action (asked for in 1560580339947020288, which shipped
--     Navigate Back/Forward instead), and focus moved by server-side Lua is
--     not drawn by the app (1576516966078750861, active). So presses
--     alternate Navigate Back and Forward, and jumps made by cmd+N or the
--     chooser are remembered, since W3's stepping fills the app's history
--     with the sessions in between. Replace with a last-place action if added.
-- W6  alt+1-9 = tab N in this session. With vertical tabs, client.tab.goto
--     counts tabs across the whole sidebar, not the current session
--     (1569858749743505570, active). So tab N comes from session.view: this
--     Mac's tab opens with session.select, and a host's tab is reached by
--     queueing client.tab.next/previous from the current tab (W3's limit).
--     Go back to client.tab.goto once it counts within the session.
--
-- Gotchas found while writing this file:
-- * "shift+tab" in a binding didn't match (macOS types a backtab); a
--   physical "shift+[Tab]" did.
-- * rex.log output doesn't appear in `rex server logs`.
-- * rex.server(label).call doesn't fill in session_id; block methods there
--   go through call("block.method", { session_id = ..., ... }).

-- Hosts. Every Mac that links this file declares the same hosts, minus
-- itself, so macbook and wini reach each other and the ddps servers.
-- Labels match the names the Mac app stores, so where the app already has
-- a host the declaration is skipped with a warning instead of doubling it.
-- Endpoints are SSH aliases: each machine's ~/.ssh/config supplies the
-- address and key (on wini, macbook and ddps4 go through the Bitwarden SSH
-- agent). The machine is read from ~/.config/llm-wiki/instance-id, the
-- identity `llm-instance` prints.
-- The Mac app doesn't show declared hosts (feedback 1568288235757637672,
-- accepted), and a host stored under the same label by the app or
-- `rex hosts add` wins over the declaration. The CLI, rex.servers() and the
-- ctrl+b s chooser see them all. Add a host in the app too to see it there.
do
  local function this_machine()
    local f = io.open((os.getenv("HOME") or "") .. "/.config/llm-wiki/instance-id")
    if not f then return nil end
    local id = f:read("*l")
    f:close()
    return id
  end
  local me = this_machine()
  local hosts = {
    { label = "macbook", endpoint = "ssh://macbook", machine = "woohyeok-macbookpro", icon = "laptopcomputer" },
    { label = "wini-ts", endpoint = "ssh://wini-ts", machine = "wini", icon = "macmini" },
    { label = "ddps1", endpoint = "ssh://ddps1", machine = "ddps-srv-1", icon = "server.rack" },
    { label = "ts-ddps", endpoint = "ssh://ts-ddps", machine = "ddps-srv-2", icon = "server.rack" },
    { label = "ddps3", endpoint = "ssh://ddps3", machine = "ddps-srv-3", icon = "server.rack" },
    { label = "ddps4", endpoint = "ssh://ddps4", machine = "ddps-srv-4", icon = "server.rack" },
    { label = "spark-ddps", endpoint = "ssh://spark-ddps", machine = "ddps-spark-1", icon = "server.rack" },
  }
  for _, h in ipairs(hosts) do
    if h.machine ~= me then
      rex.host{ label = h.label, endpoint = h.endpoint, icon = h.icon }
    end
  end
end

-- WORKAROUND(W1): bind keys by physical position so they work with the Korean input source.
-- With Korean on, s types ㄴ and ` types ₩, so a binding written as "ctrl+b>s"
-- would not match. Every rex.bind below goes through this: each letter,
-- digit or punctuation key becomes its US-layout name in brackets, such as
-- "ctrl+[KeyB]>[KeyS]". Named keys (enter, escape, left, …) stay as written.
do
  local codes = {
    ["`"] = "Backquote", ["-"] = "Minus", ["="] = "Equal",
    ["["] = "BracketLeft", ["]"] = "BracketRight", ["\\"] = "Backslash",
    [";"] = "Semicolon", ["'"] = "Quote", [","] = "Comma", ["."] = "Period", ["/"] = "Slash",
  }
  local function physical_step(step)
    local mods, key = step:match("^(.*%+)(.)$")
    if not mods then mods, key = "", step end
    if #key ~= 1 then return step end
    local code
    if key:match("%a") then code = "Key" .. key:upper()
    elseif key:match("%d") then code = "Digit" .. key
    else code = codes[key] end
    return code and (mods .. "[" .. code .. "]") or step
  end
  local function physical(spec)
    local mode, keys = spec:match("^([^/]+/)(.+)$")
    if not mode then mode, keys = "", spec end
    local steps = {}
    for step in (keys .. ">"):gmatch("(.-)>") do table.insert(steps, physical_step(step)) end
    return mode .. table.concat(steps, ">")
  end
  local bind = rex.bind
  rex.bind = function(key, ...) return bind(physical(key), ...) end
end

-- tmux (~/.config/tmux/tmux.conf), prefix ctrl+b
-- WORKAROUND(W2): "repeat" mode stands in for tmux bind -r.
rex.mode("repeat", { exclusive = true })
rex.bind("ctrl+b>r", "client.mode.enter", { name = "repeat" })
rex.bind("repeat/enter", "client.mode.exit")
rex.bind("repeat/escape", "client.mode.exit")

rex.bind("ctrl+b>ctrl+a", "pane.send_key", { key = "ctrl+b" })
rex.bind("ctrl+b>e", "edit_config") -- tmux.conf:35 edits the config and reloads it; see edit_config
rex.bind("ctrl+l", "pane.send_key", { key = "ctrl+l" })
rex.bind("ctrl+b>ctrl+c", "session.new")
rex.bind("ctrl+b>-", "pane.split", { direction = "down" })
rex.bind("ctrl+b>shift+-", "pane.split", { direction = "right" })
rex.bind("ctrl+b>z", "pane.zoom") -- tmux default (resize-pane -Z), not in tmux.conf
rex.bind("ctrl+b>shift+r", "client.config.reload") -- tmux.conf:38 (prefix r is the repeat mode here)
-- tmux.conf:104 last-window and tmux.conf:73 switch-client -l in one key:
-- back to where you were before, in any tab, session or host; see last_place.
rex.bind("ctrl+b>tab", "last_place")
-- tmux.conf:102-103 swap-window, repeatable
rex.bind("ctrl+b>ctrl+shift+h", "client.tab.move", { direction = "backward" })
rex.bind("repeat/ctrl+shift+h", "client.tab.move", { direction = "backward" })
rex.bind("ctrl+b>ctrl+shift+l", "client.tab.move", { direction = "forward" })
rex.bind("repeat/ctrl+shift+l", "client.tab.move", { direction = "forward" })
-- Copy mode: tmux.conf:117 prefix Enter. Rex's copy mode already has v, ctrl+v,
-- y and esc; tmux.conf:123-124 make H and L go to the start and end of the line
-- (Rex's default is the top and bottom of the screen, as in vim).
rex.bind("ctrl+b>enter", "pane.copy_mode.enter")
rex.bind("copy/shift+h", "pane.copy_mode.move", { to = "line_start" })
rex.bind("copy/shift+l", "pane.copy_mode.move", { to = "line_end" })
rex.bind("ctrl+b>h", "pane.focus", { direction = "left" })
rex.bind("repeat/h", "pane.focus", { direction = "left" })
rex.bind("ctrl+b>j", "pane.focus", { direction = "down" })
rex.bind("repeat/j", "pane.focus", { direction = "down" })
rex.bind("ctrl+b>k", "pane.focus", { direction = "up" })
rex.bind("repeat/k", "pane.focus", { direction = "up" })
rex.bind("ctrl+b>l", "pane.focus", { direction = "right" })
rex.bind("repeat/l", "pane.focus", { direction = "right" })
rex.bind("ctrl+b>shift+.", "pane.move", { direction = "down" })
rex.bind("ctrl+b>shift+,", "pane.move", { direction = "up" })
rex.bind("ctrl+b>shift+h", "pane.resize", { amount = 2, direction = "left" })
rex.bind("repeat/shift+h", "pane.resize", { amount = 2, direction = "left" })
rex.bind("ctrl+b>shift+j", "pane.resize", { amount = 2, direction = "down" })
rex.bind("repeat/shift+j", "pane.resize", { amount = 2, direction = "down" })
rex.bind("ctrl+b>shift+k", "pane.resize", { amount = 2, direction = "up" })
rex.bind("repeat/shift+k", "pane.resize", { amount = 2, direction = "up" })
rex.bind("ctrl+b>shift+l", "pane.resize", { amount = 2, direction = "right" })
rex.bind("repeat/shift+l", "pane.resize", { amount = 2, direction = "right" })
rex.bind("ctrl+b>ctrl+h", "client.tab.previous")
rex.bind("repeat/ctrl+h", "client.tab.previous")
rex.bind("ctrl+b>ctrl+l", "client.tab.next")
rex.bind("repeat/ctrl+l", "client.tab.next")

-- Ghostty (~/.config/ghostty/config), prefix ctrl+a
rex.bind("ctrl+a>ctrl+a", "pane.send_key", { key = "ctrl+a" })
rex.bind("ctrl+a>shift+'", "pane.split", { direction = "right" })
rex.bind("ctrl+a>shift+5", "pane.split", { direction = "down" })
rex.bind("ctrl+a>h", "pane.focus", { direction = "left" })
rex.bind("ctrl+a>j", "pane.focus", { direction = "down" })
rex.bind("ctrl+a>k", "pane.focus", { direction = "up" })
rex.bind("ctrl+a>l", "pane.focus", { direction = "right" })
rex.bind("ctrl+a>left", "pane.focus", { direction = "left" })
rex.bind("ctrl+a>down", "pane.focus", { direction = "down" })
rex.bind("ctrl+a>up", "pane.focus", { direction = "up" })
rex.bind("ctrl+a>right", "pane.focus", { direction = "right" })
rex.bind("alt+cmd+left", "client.tab.previous")
rex.bind("alt+cmd+right", "client.tab.next")

-- iTerm2 (GlobalKeyMap)
rex.bind("cmd+;", "pane.send_key", { key = "esc" })
rex.bind("alt+backspace", "pane.send_key", { key = "ctrl+w" })
rex.bind("cmd+delete", "pane.send_key", { key = "ctrl+k" })
rex.bind("shift+cmd+left", "client.tab.move", { direction = "backward" })
rex.bind("shift+cmd+right", "client.tab.move", { direction = "forward" })

-- WezTerm (~/.config/wezterm/keys.lua), leader ctrl+a
rex.bind("ctrl+a>r", "client.mode.enter", { name = "resize_panes" })
rex.bind("resize_panes/j", "pane.resize", { amount = 3, direction = "down" })
rex.bind("resize_panes/k", "pane.resize", { amount = 3, direction = "up" })
rex.bind("resize_panes/h", "pane.resize", { amount = 3, direction = "left" })
rex.bind("resize_panes/l", "pane.resize", { amount = 3, direction = "right" })
rex.bind("`", "pane.send_key", { key = "`" })
-- Tabs and sessions by number: alt+N = tab N in this session, cmd+N = session N
-- Session N counts across the sidebar: this Mac's sessions first, then each
-- SSH host's sessions in the order the app lists the hosts.
--
-- WORKAROUND(W3). Why it is built this way:
-- * In a host's session, ctx.server names that host and rex.call goes there,
--   and the local server is not reachable through rex.server(). The local
--   list is then read with the rex CLI.
-- * A queued session.select only finds sessions on this Mac's server, so a
--   host's session is reached by stepping with session.next/previous from
--   the session in focus (or from the last local session).
local REX_CLI = os.getenv("HOME")
  .. "/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"
local LOCAL_SOCKET = "unix://" .. os.getenv("HOME") .. "/Library/Application%20Support/rex/server.sock"

local function local_sessions(ctx)
  if not ctx.server then
    local r, err = rex.call("session.list")
    if not r then error(err, 0) end
    return r.sessions or {}
  end
  local r, err = rex.exec({ REX_CLI, "-S", LOCAL_SOCKET, "api", "call", "session.list" }, { timeout = 5 })
  if not r then error(err, 0) end
  if not r.ok then error("listing local sessions failed: " .. r.stderr, 0) end
  return rex.json.decode(r.stdout).sessions or {}
end

-- Every session in sidebar order: this Mac's first, then each host's.
local function all_sessions(ctx)
  local list = {}
  for _, s in ipairs(local_sessions(ctx)) do
    table.insert(list, { id = s.session_id, label = s.label })
  end
  local last_local = #list
  for _, host in ipairs(rex.servers()) do
    local r = rex.server(host).call("session.list")
    for _, s in ipairs(r and r.sessions or {}) do
      table.insert(list, { server = host, id = s.session_id, label = s.label })
    end
  end
  return list, last_local
end

-- Session names carry their cmd+N number, as in "(2) Vivace". plain_label
-- drops it; renumber_sessions puts the current number back on each session
-- whose name doesn't have it yet (new sessions, reordering, agents renaming).
local NUMBER_PREFIX = "^%(%d%d?%d?%)%s+"
local function plain_label(label)
  return ((label or ""):gsub(NUMBER_PREFIX, ""))
end
local function renumber_sessions(ctx, list)
  for i, e in ipairs(list) do
    local want = "(" .. i .. ") " .. plain_label(e.label)
    if want ~= e.label then
      local args = { session_id = e.id, label = want }
      if e.server then
        rex.server(e.server).call("session.set_label", args)
      elseif not ctx.server then
        rex.call("session.set_label", args)
      else -- in a host's session the local server is reached through the CLI (W3)
        rex.exec({ REX_CLI, "-S", LOCAL_SOCKET, "api", "call", "session.set_label", rex.json.encode(args) }, { timeout = 5 })
      end
      e.label = want
    end
  end
end

local function is_current(ctx, e)
  return ctx.session_id ~= nil and e.id == ctx.session_id and e.server == ctx.server
end

-- The last jump made by cmd+N, the chooser or last_place: where it started
-- and where it went, so last_place can return without the app's history.
local last_jump = nil
local function place_of(server, session) return (server or "local") .. "|" .. tostring(session) end

-- WORKAROUND(W3): a host's session is reached by stepping.
local function go_to_index(ctx, list, last_local, index)
  local target = list[index]
  if not target then return end
  last_jump = { from = place_of(ctx.server, ctx.session_id), from_server = ctx.server, from_session = ctx.session_id,
                to = place_of(target.server, target.id), to_server = target.server, to_session = target.id }
  if not target.server then
    rex.client.queue("session.select", { session_id = target.id })
    return
  end

  local cur
  for i, e in ipairs(list) do
    if is_current(ctx, e) then cur = i end
  end
  if not cur then
    if last_local == 0 then error("no session on this Mac to start from", 0) end
    rex.client.queue("session.select", { session_id = list[last_local].id })
    cur = last_local
  end
  local step = index > cur and "session.next" or "session.previous"
  for _ = 1, math.abs(index - cur) do rex.client.queue(step) end
end

rex.action{
  name = "goto_session",
  title = "Go to Session",
  args = { index = "integer" },
  run = function(ctx, args)
    local list, last_local = all_sessions(ctx)
    renumber_sessions(ctx, list)
    go_to_index(ctx, list, last_local, args.index)
  end,
}

rex.action{
  name = "renumber_sessions",
  title = "Number Session Names",
  run = function(ctx, args) renumber_sessions(ctx, (all_sessions(ctx))) end,
}
rex.bind("ctrl+b>shift+n", "renumber_sessions")
-- WORKAROUND(W6): tab N of the current session, in session.view order.
rex.action{
  name = "goto_tab",
  title = "Go to Tab in This Session",
  args = { index = "integer" },
  run = function(ctx, args)
    if not ctx.session_id then return end
    local api = ctx.server and rex.server(ctx.server) or rex
    local view = api.call("session.view", { session_id = ctx.session_id })
    local windows = view and view.windows or {}
    local target = windows[args.index]
    if not target then return end
    if not ctx.server then
      rex.client.queue("session.select", { session_id = ctx.session_id, window_id = target.window_id })
      return
    end
    -- A host's tab: step from the tab holding the pane the key came from.
    local current
    if ctx.block_id then
      local b = api.call("session.describe_block", { session_id = ctx.session_id, block_id = ctx.block_id })
      current = b and b.block and b.block.window_id
    end
    current = current or view.active_window_id
    for i, w in ipairs(windows) do
      if w.window_id == current then
        local step = args.index > i and "client.tab.next" or "client.tab.previous"
        for _ = 1, math.abs(args.index - i) do rex.client.queue(step) end
        return
      end
    end
  end,
}
for i = 1, 9 do
  rex.bind("alt+" .. i, "goto_tab", { index = i })
  rex.bind("cmd+" .. i, "goto_session", { index = i })
end

-- Edit init.lua in a new tab, like tmux.conf:35 (prefix e): opens
-- $VISUAL/$EDITOR (nvim if unset) and reloads the config when it exits.
-- The tab opens on this Mac: in the current session, or in this Mac's first
-- session when the key is pressed in a host's session.
rex.action{
  name = "edit_config",
  title = "Edit Rex Config",
  run = function(ctx, args)
    local home = os.getenv("HOME")
    local dir = (os.getenv("XDG_CONFIG_HOME") or (home .. "/.config")) .. "/rex"
    local config = os.getenv("REX_CONFIG") or (dir .. "/init.lua")
    local sid = (not ctx.server) and ctx.session_id or nil
    if not sid then
      local first = local_sessions(ctx)[1]
      sid = first and first.session_id
    end
    if not sid then error("no session on this Mac to open the editor in", 0) end
    local script = [[${VISUAL:-${EDITOR:-nvim}} "$1" || exit
if ! "$2" -S "$3" config reload; then printf '\nReload failed. Press Enter to close. '; read _; fi]]
    local r, err = rex.exec({
      REX_CLI, "-S", LOCAL_SOCKET, "window", "new", "init.lua", "-s", sid, "-c", dir, "--json",
      "--", "sh", "-c", script, "sh", config, REX_CLI, LOCAL_SOCKET,
    }, { timeout = 10 })
    if not (r and r.ok) then error("could not open the editor: " .. tostring(r and r.stderr or err), 0) end
    rex.client.queue("session.select", { session_id = sid, window_id = rex.json.decode(r.stdout).window_id })
  end,
}

-- WORKAROUND(W5). tmux last-window / switch-client -l (prefix Tab), across tabs, sessions and
-- hosts: toggle between where you are and where you were before. The app's
-- Navigate Back/Forward history spans panes, tabs, sessions and hosts, but
-- Back alone keeps going further back, so presses alternate Back and Forward
-- while you stay where the last press took you, and start over with Back
-- once you have moved somewhere else yourself.
local last_place_state = nil
rex.action{
  name = "last_place",
  title = "Last Place (any session or host)",
  run = function(ctx, args)
    -- After a jump made by these keys, go straight back to where it started.
    local at = place_of(ctx.server, ctx.session_id)
    -- In a host's session the app may not say which session you're in; then
    -- being on the host the jump went to counts as being where it landed.
    local landed = last_jump and ctx.server == last_jump.to_server
      and (ctx.session_id == nil or ctx.session_id == last_jump.to_session)
    if landed and last_jump.from_session then
      local list, last_local = all_sessions(ctx)
      for i, e in ipairs(list) do
        if e.server == last_jump.from_server and e.id == last_jump.from_session then
          last_place_state = nil
          return go_to_index(ctx, list, last_local, i)
        end
      end
    end
    -- Otherwise you moved yourself: toggle through the app's history.
    local here = table.concat({ ctx.server or "local", ctx.session_id or "?", ctx.block_id or "?" }, "|")
    local st = last_place_state
    local go
    if st and here ~= st.from and (st.fresh or st.expect == here) then
      go = st.next
      last_place_state = {
        expect = st.from, from = here,
        next = go == "client.navigate.back" and "client.navigate.forward" or "client.navigate.back",
      }
    else
      go = "client.navigate.back"
      last_place_state = { fresh = true, from = here, next = "client.navigate.forward" }
    end
    last_jump = nil
    rex.client.queue(go)
  end,
}

-- Option+` (see the binding below) toggles btop in a floating pane over the current tab, like
-- tmux/tmux.conf.local (M-`). It opens at 80% of the window (tmux used 60%),
-- and closing it remembers its size and place. The place is kept in a state
-- file, so it survives config reloads and Rex restarts, as tmux kept it for
-- the life of its server. In a host's session btop runs on that host.
local BTOP_DEFAULT_BOUNDS = { 0.1, 0.1, 0.8, 0.8 }
local BTOP_STATE_FILE = (os.getenv("XDG_STATE_HOME") or (os.getenv("HOME") .. "/.local/state"))
  .. "/rex/btop-bounds"
local function read_btop_bounds()
  local f = io.open(BTOP_STATE_FILE, "r")
  if not f then return nil end
  local text = f:read("*a"); f:close()
  local b = { text:match("^%s*([%d.]+)%s+([%d.]+)%s+([%d.]+)%s+([%d.]+)") }
  for i = 1, 4 do b[i] = tonumber(b[i]) end
  if #b == 4 and b[3] > 0 and b[4] > 0 then return b end
end
local function save_btop_bounds(b)
  -- os.execute isn't available in Rex's Lua, so the directory is made with rex.exec.
  rex.exec({ "mkdir", "-p", (BTOP_STATE_FILE:gsub("/[^/]+$", "")) })
  local f = io.open(BTOP_STATE_FILE, "w")
  if f then f:write(table.concat(b, " "), "\n"); f:close() end
end
local btop_bounds = read_btop_bounds()
rex.action{
  name = "toggle_btop",
  title = "Toggle btop",
  run = function(ctx, args)
    if not ctx.session_id then return end
    local api = ctx.server and rex.server(ctx.server) or rex
    local view = api.call("session.view", { session_id = ctx.session_id })
    if not view then return end
    local window_id
    if ctx.block_id then
      local b = api.call("session.describe_block", { session_id = ctx.session_id, block_id = ctx.block_id })
      window_id = b and b.block and b.block.window_id
    end
    window_id = window_id or view.active_window_id
    for _, w in ipairs(view.windows or {}) do
      if w.window_id == window_id then
        for _, layer in ipairs(w.layers or {}) do
          for _, blk in ipairs(layer.kind == "floating" and layer.blocks or {}) do
            if blk.label == "btop" then
              btop_bounds = layer.bounds
              save_btop_bounds(btop_bounds)
              api.call("session.close_layer", { session_id = ctx.session_id, layer_id = layer.layer_id })
              return
            end
          end
        end
      end
    end
    api.call("session.new_layer", {
      session_id = ctx.session_id, window_id = window_id,
      bounds = btop_bounds or BTOP_DEFAULT_BOUNDS, focus = true,
      layout = { block = {
        flavor = "com.superlogical.terminal.shell", label = "btop", options = { command = { "btop" } },
      } },
    })
  end,
}
-- The key you press is Option+`; Karabiner turns it into Ctrl+Option+` in Rex
-- (.config/karabiner, "Option+` → Ctrl+Option+` in Rex"). With the Korean
-- input source Karabiner turns the bare backtick key into Option+`, which the
-- input method types as a backtick, even in the middle of a syllable. So
-- Option+` itself must stay unbound here, or Korean backticks open btop.
rex.bind("ctrl+alt+`", "toggle_btop")

-- Hosts in sidebar order: false stands for this Mac.
local function known_hosts()
  local hosts, seen = { false }, {}
  for _, h in ipairs(rex.servers()) do
    if not seen[h] then seen[h] = true; table.insert(hosts, h) end
  end
  return hosts
end
local function host_name(h) return h or "이 Mac" end

-- Palette version of the picker: this host's sessions, then "다른 호스트…".
-- Used from the command palette, and when the tmux-style chooser can't open.
local function pick_with_palette(ctx)
  local list, last_local = all_sessions(ctx)
  local hosts = known_hosts()
  local function count_on(h)
    local n = 0
    for _, e in ipairs(list) do if e.server == h then n = n + 1 end end
    return n
  end

  local host = ctx.server -- nil on this Mac
  while true do
    local items = {}
    for i, e in ipairs(list) do
      if e.server == host then
        table.insert(items, {
          id = tostring(i),
          title = plain_label(e.label or e.id),
          icon = "terminal",
          detail = is_current(ctx, e) and "현재" or (i <= 9 and ("⌘" .. i) or nil),
        })
      end
    end
    if #hosts > 1 then
      table.insert(items, { id = "hosts", title = "다른 호스트…", icon = "server" })
    end
    local choice = rex.ui.pick{
      title = host_name(host) .. "의 세션",
      placeholder = "세션 이름으로 찾기",
      items = items,
    }
    if choice == nil then return end
    if choice ~= "hosts" then
      go_to_index(ctx, list, last_local, tonumber(choice))
      return
    end

    local host_items = {}
    for _, h in ipairs(hosts) do
      table.insert(host_items, {
        id = h and ("host:" .. h) or "local",
        title = host_name(h),
        subtitle = count_on(h or nil) .. "개 세션",
        icon = h and "server" or "terminal",
        detail = ((h or nil) == ctx.server) and "현재" or nil,
      })
    end
    local picked = rex.ui.pick{ title = "호스트", placeholder = "호스트 찾기", items = host_items }
    if picked == nil then return end
    host = (picked ~= "local") and picked:sub(#"host:" + 1) or nil
  end
end

rex.action{
  name = "pick_session",
  title = "Pick Session…",
  run = function(ctx, args) pick_with_palette(ctx) end,
}

-- WORKAROUND(W4). tmux-style chooser (prefix s), like ssht + tmux choose-tree -Z.
-- A floating pane lists hosts > sessions > tabs, with a preview of the tabs
-- under the cursor below it. Only the current host starts expanded. Keys go
-- to the exclusive key mode "choose", one short action per key, so nothing
-- waits on the person. Rex's mode popup lists the keys:
--   j/k move   l expand (or open a tab)   h collapse   enter open
--   1-9 open session N (same numbers as cmd+N)   w tab/pane tree   q/esc close
-- The pane only displays: it runs `cat` in raw mode, and each key action
-- types the next frame into it.
local chooser = nil

local function api_for(server) return server and rex.server(server) or rex end
local function host_key(h) return h or "@local" end

-- Text cells: Hangul and other wide characters take two columns.
local function utf8_chars(s) return s:gmatch("[%z\1-\127\194-\244][\128-\191]*") end
local function char_width(ch)
  local b1 = ch:byte(1)
  if not b1 or b1 < 0x80 then return 1 end
  local b2, b3, b4 = (ch:byte(2) or 128) % 64, (ch:byte(3) or 128) % 64, (ch:byte(4) or 128) % 64
  local cp
  if b1 >= 0xF0 then cp = (b1 % 8) * 262144 + b2 * 4096 + b3 * 64 + b4
  elseif b1 >= 0xE0 then cp = (b1 % 16) * 4096 + b2 * 64 + b3
  else cp = (b1 % 32) * 64 + b2 end
  if (cp >= 0x1100 and cp <= 0x115F) or (cp >= 0x2E80 and cp <= 0xA4CF) or (cp >= 0xAC00 and cp <= 0xD7A3)
    or (cp >= 0xF900 and cp <= 0xFAFF) or (cp >= 0xFE30 and cp <= 0xFE4F) or (cp >= 0xFF00 and cp <= 0xFF60)
    or (cp >= 0xFFE0 and cp <= 0xFFE6) or (cp >= 0x1F300 and cp <= 0x1FAFF) then
    return 2
  end
  return 1
end
local function swidth(s)
  local w = 0
  for ch in utf8_chars(s) do w = w + char_width(ch) end
  return w
end
-- Exactly w columns of s, cut or padded with spaces.
-- A row of w cells: ch[i] is the character ("" for the right half of a wide
-- one) and st[i] the SGR escape codes it is drawn with ("" for plain).
local function new_cells(w)
  local c = { ch = {}, st = {}, w = w }
  for i = 1, w do c.ch[i], c.st[i] = " ", "" end
  return c
end
-- Write s over cells from column x in style st.
local function put(c, x, s, st)
  st = st or ""
  local i = x
  for ch in utf8_chars(s) do
    local cw = char_width(ch)
    if i + cw - 1 > c.w then break end
    -- Starting on the right half of a wide character: blank its left half.
    if i == x and c.ch[i] == "" and i > 1 then c.ch[i - 1] = " " end
    c.ch[i], c.st[i] = ch, st
    if cw == 2 then c.ch[i + 1], c.st[i + 1] = "", st end
    i = i + cw
  end
  -- Ending on the left half of a wide character: blank its right half.
  if i <= c.w and c.ch[i] == "" then c.ch[i] = " " end
end
local function cells_str(c)
  local out, cur = {}, ""
  for i = 1, c.w do
    if c.ch[i] ~= "" then
      local st = c.st[i]
      if st ~= cur then table.insert(out, "\27[0m" .. st); cur = st end
      table.insert(out, c.ch[i])
    end
  end
  if cur ~= "" then table.insert(out, "\27[0m") end
  return table.concat(out)
end
local function to_cells(s, w)
  s = (s:gsub("\t", "    "))
  s = (s:gsub("[%z\1-\31\127]", ""))
  local c = new_cells(w)
  put(c, 1, s)
  return c
end
local function fit(s, w) return cells_str(to_cells(s, w)) end

-- One line of a terminal's "vt" format (text with SGR color codes and
-- cursor-forward moves) as w cells, keeping its colors.
local function vt_cells(line, w)
  local c = new_cells(w)
  local n, style, i, len = 0, "", 1, #line
  local function add(ch, cw, st)
    if n + cw > w then return false end
    n = n + 1; c.ch[n], c.st[n] = ch, st
    if cw == 2 then n = n + 1; c.ch[n], c.st[n] = "", st end
    return true
  end
  while i <= len and n < w do
    local b = line:byte(i)
    if b == 27 then
      local nb = line:sub(i + 1, i + 1)
      if nb == "[" then
        local params, final, e = line:match("^%[([%d;:?<=>]*)([%a@`~])()", i + 1)
        if not final then break end
        if final == "m" then
          if params == "" or params == "0" then
            style = ""
          elseif params:sub(1, 2) == "0;" then
            style = "\27[" .. params:sub(3) .. "m"
          else
            style = style .. "\27[" .. params .. "m"
          end
        elseif final == "C" then
          for _ = 1, tonumber(params) or 1 do if not add(" ", 1, "") then break end end
        end
        i = e
      elseif nb == "]" then -- OSC, such as a hyperlink: skip to BEL or ST
        local bel, st = line:find("\7", i + 2, true), line:find("\27\\", i + 2, true)
        i = math.min(bel and bel + 1 or len + 1, st and st + 2 or len + 1)
      else
        i = i + 2
      end
    elseif b < 32 or b == 127 then
      if b == 9 then add(" ", 1, style) end
      i = i + 1
    else
      local ch = line:match("^[%z\1-\127\194-\244][\128-\191]*", i)
      if not ch then i = i + 1
      else
        if not add(ch, char_width(ch), style) then break end
        i = i + #ch
      end
    end
  end
  return c
end

local function tab_name(w)
  if (w.label == nil or w.label == "" or w.label:match("^Window %x+$")) and w.title and w.title ~= "" then
    return w.title
  end
  return w.label or w.window_id
end

-- Reads one session's tabs, with titles and the end of each tab's screen
-- when asked. Runs here for a host's session (call = rex.server(h).call)
-- and through the CLI for this Mac's sessions, so it also works from a
-- host's session.
local SESSION_READER = [[
local call, sid, opts = ...
local TAIL = 16000
local v = call("session.view", { session_id = sid })
if not v then
  local a = call("session.attach", { session_id = sid })
  v = a and a.view
end
v = v or {}
local s = { active = v.active_window_id, windows = {} }
for _, w in ipairs(v.windows or {}) do
  local b = w.focused_block_id
  local win = { window_id = w.window_id, label = w.label }
  if opts.titles and b then
    local t = call("block.method", { session_id = sid, block_id = b, method = "title" })
    win.title = t and t.title
  end
  if opts.tails and b then
    local f = call("block.method", { session_id = sid, block_id = b, method = "format",
      args = { format = "vt", max_bytes = 2 } })
    if f and f.id and f.total then
      local r = call("block.method", { session_id = sid, block_id = b, method = "blob_read",
        args = { id = f.id, offset = math.max(0, f.total - TAIL), max_bytes = 200000 } })
      win.tail = r and r.data
    elseif f then
      win.tail = f.content
    end
  end
  table.insert(s.windows, win)
end
return s
]]
local read_session = loadstring(SESSION_READER)

local function to_info(s)
  local info = { tabs = {} }
  for _, w in ipairs(s and s.windows or {}) do
    table.insert(info.tabs, { window_id = w.window_id, name = tab_name(w), active = w.window_id == s.active, tail = w.tail })
  end
  return info
end

-- Fill st.info for the given session indexes.
local function load_sessions(st, indexes, opts)
  local local_ids = {}
  for _, i in ipairs(indexes) do
    local e = st.list[i]
    if e.server then
      local api = rex.server(e.server)
      st.info[i] = to_info(read_session(function(m, a) return api.call(m, a) end, e.id, opts))
    else
      table.insert(local_ids, ("%q"):format(e.id))
    end
  end
  if #local_ids == 0 then return end
  local code = "local reader = loadstring(" .. ("%q"):format(SESSION_READER) .. ")\n"
    .. "local out = {}\n"
    .. "for _, sid in ipairs({" .. table.concat(local_ids, ",") .. "}) do\n"
    .. "  out[sid] = reader(rex.call, sid, { titles = " .. tostring(opts.titles == true)
    .. ", tails = " .. tostring(opts.tails == true) .. " })\n"
    .. "end\nreturn out"
  local r = rex.exec({ REX_CLI, "-S", LOCAL_SOCKET, "do", "-e", code }, { timeout = 15 })
  local out = (r and r.ok) and rex.json.decode(r.stdout) or {}
  for _, i in ipairs(indexes) do
    local e = st.list[i]
    if not e.server then st.info[i] = to_info(out[e.id]) end
  end
end

local function ensure_full(st, i)
  if not st.full[i] then
    load_sessions(st, { i }, { titles = true, tails = true })
    st.full[i] = true
  end
  return st.info[i] or { tabs = {} }
end

local function chooser_rows(st)
  local rows = {}
  for _, h in ipairs(st.hosts) do
    local host = h or nil
    table.insert(rows, { kind = "host", host = host })
    if st.expanded[host_key(host)] then
      for i, e in ipairs(st.list) do
        if e.server == host then
          table.insert(rows, { kind = "session", index = i, host = host })
          if st.open_sessions[i] and st.full[i] then
            local n = #st.info[i].tabs
            for t = 1, n do
              table.insert(rows, { kind = "tab", index = i, tab = t, host = host, last = t == n })
            end
          end
        end
      end
    end
  end
  return rows
end

local HIGHLIGHT = "\27[30;48;2;250;227;176m"
local function row_segments(st, row)
  if row.kind == "host" then
    local n = 0
    for _, e in ipairs(st.list) do if e.server == row.host then n = n + 1 end end
    return {
      { (st.expanded[host_key(row.host)] and "▾ " or "▸ "), "\27[90m" },
      { host_name(row.host), "\27[1;34m" },
      { "  세션 " .. n .. "개", "\27[90m" },
    }
  elseif row.kind == "session" then
    local i, e = row.index, st.list[row.index]
    local tabs = st.info[i] and st.info[i].tabs or {}
    local sign = #tabs > 0 and (st.open_sessions[i] and "-" or "+") or " "
    return {
      { "  (" .. i .. ") ", "" },
      { sign, "\27[32m" },
      { " " .. plain_label(e.label or e.id) .. ": 탭 " .. #tabs .. "개", "" },
      { is_current(st.ctx, e) and " (현재)" or "", "\27[33m" },
    }
  else
    local tab = st.info[row.index].tabs[row.tab]
    return {
      { "        " .. (row.last and "└─> " or "├─> "), "\27[90m" },
      { row.tab .. ": " .. tab.name, "" },
      { tab.active and " *" or "", "\27[33m" },
    }
  end
end
local function render_row(segs, w, highlight)
  local plain = {}
  for _, s in ipairs(segs) do table.insert(plain, s[1]) end
  if highlight then return HIGHLIGHT .. fit(table.concat(plain), w) .. "\27[0m" end
  local out, used = {}, 0
  for _, s in ipairs(segs) do
    local sw = swidth(s[1])
    if used + sw > w then
      table.insert(out, s[2] .. fit(s[1], w - used) .. "\27[0m"); used = w; break
    end
    table.insert(out, (s[2] ~= "" and (s[2] .. s[1] .. "\27[0m")) or s[1]); used = used + sw
  end
  return table.concat(out) .. string.rep(" ", w - used)
end

-- The last h lines of a tab's screen.
local function tail_lines(tail, h)
  local lines = {}
  for line in ((tail or "") .. "\n"):gmatch("(.-)\r?\n") do table.insert(lines, line) end
  if #lines > h then table.remove(lines, 1) end -- the first line may be cut
  local function blank(line) return (line:gsub("\27%[[%d;:?<=>]*[%a@`~]", "")):match("^%s*$") end
  while #lines > 0 and blank(lines[#lines]) do table.remove(lines) end
  local first = math.max(1, #lines - h + 1)
  local out = {}
  for k = first, #lines do table.insert(out, lines[k]) end
  return out
end

local BORDER, LABEL, DIM = "\27[90m", "\27[36m", "\27[0m"
local function preview_lines(st, row, w, h)
  local title, cols = "", {}
  if row and row.kind ~= "host" then
    local info, e = ensure_full(st, row.index), st.list[row.index]
    if row.kind == "session" then
      title = plain_label(e.label or e.id) .. " (view: preview)"
      for t, tab in ipairs(info.tabs) do
        if t <= 6 then table.insert(cols, { label = t .. ":" .. tab.name, tail = tab.tail }) end
      end
    elseif info.tabs[row.tab] then
      local tab = info.tabs[row.tab]
      title = plain_label(e.label or e.id) .. " › " .. tab.name
      cols = { { label = row.tab .. ":" .. tab.name, tail = tab.tail } }
    end
  elseif row then
    title = host_name(row.host)
  end
  local iw, ih = w - 2, h - 2
  title = " " .. fit(title, math.min(swidth(title), math.max(0, iw - 3))) .. " "
  local lines = { BORDER .. "┌─" .. DIM .. title .. BORDER .. string.rep("─", math.max(0, iw - 1 - swidth(title))) .. "┐" .. DIM }
  local grid = {}
  for r = 1, ih do grid[r] = {} end
  if #cols == 0 then
    local msg = to_cells("", iw)
    put(msg, math.max(1, math.floor((iw - 34) / 2)), "세션이나 탭을 고르면 미리보기가 보여요", BORDER)
    for r = 1, ih do grid[r] = { cells_str(r == math.floor(ih / 2) and msg or to_cells("", iw)) } end
  else
    local n = #cols
    local cw = math.floor((iw - (n - 1)) / n)
    for c, col in ipairs(cols) do
      local width = (c == n) and (iw - (n - 1) - cw * (n - 1)) or cw
      local body = tail_lines(col.tail, ih)
      local cut = to_cells(col.label, math.min(swidth(col.label), math.max(1, width - 4)))
      local label = table.concat(cut.ch)
      col.label_fit = label
      local bw = swidth(label) + 2
      local bx = math.max(1, math.floor((width - bw) / 2) + 1)
      local mid = math.max(2, math.floor(ih / 2))
      for r = 1, ih do
        local cells = vt_cells(body[r] or "", width)
        if r == mid - 1 then put(cells, bx, "┌" .. string.rep("─", bw - 2) .. "┐", BORDER)
        elseif r == mid then
          put(cells, bx, "│", BORDER); put(cells, bx + 1, col.label_fit, LABEL); put(cells, bx + bw - 1, "│", BORDER)
        elseif r == mid + 1 then put(cells, bx, "└" .. string.rep("─", bw - 2) .. "┘", BORDER) end
        table.insert(grid[r], cells_str(cells))
      end
    end
  end
  for r = 1, ih do
    table.insert(lines, BORDER .. "│" .. DIM .. table.concat(grid[r], BORDER .. "│" .. DIM) .. BORDER .. "│" .. DIM)
  end
  table.insert(lines, BORDER .. "└" .. string.rep("─", iw) .. "┘" .. DIM)
  return lines
end

local function chooser_frame(st)
  local rows = chooser_rows(st)
  if st.cursor > #rows then st.cursor = #rows end
  if st.cursor < 1 then st.cursor = 1 end
  local w, h = st.cols, st.rows
  local ph = math.max(8, math.floor(h * 0.55))
  local lh = h - ph - 1
  if lh < 3 then lh = 3; ph = math.max(3, h - lh - 1) end
  if st.cursor < st.top then st.top = st.cursor end
  if st.cursor > st.top + lh - 1 then st.top = st.cursor - lh + 1 end
  local out = {}
  for k = 0, lh - 1 do
    local r = st.top + k
    table.insert(out, rows[r] and render_row(row_segments(st, rows[r]), w, r == st.cursor) or string.rep(" ", w))
  end
  table.insert(out, string.rep(" ", w))
  for _, line in ipairs(preview_lines(st, rows[st.cursor], w, ph)) do table.insert(out, line) end
  return "\27[?25l\27[H\27[2J" .. table.concat(out, "\r\n")
end

local function block_size(server, session_id, block_id)
  local r = api_for(server).call("block.method", { session_id = session_id, block_id = block_id, method = "size" })
  if r and r.columns and r.columns > 0 then return r.columns, r.rows end
end

local function chooser_draw(st)
  local c, r = block_size(st.server, st.session_id, st.block)
  if c then st.cols, st.rows = c, r end
  -- block.method with an explicit session: calls to a host don't fill one in.
  api_for(st.server).call("block.method", {
    session_id = st.session_id, block_id = st.block, method = "write", args = { data = chooser_frame(st) },
  })
end

local function chooser_close()
  local st = chooser
  chooser = nil
  if st and st.layer then
    local api = api_for(st.server)
    api.call("session.close_layer", { session_id = st.session_id, layer_id = st.layer })
    -- The chooser took focus when it opened; give it back to the pane that had it.
    if st.ctx.block_id then
      api.call("session.focus_block", { session_id = st.session_id, block_id = st.ctx.block_id })
    end
  end
end

local function chooser_done()
  chooser_close()
  rex.client.queue("client.mode.exit")
end

local function open_session(st, index)
  if not st.list[index] then return end
  chooser_done()
  go_to_index(st.ctx, st.list, st.last_local, index)
end

local function open_tab(st, index, t)
  local e, tab = st.list[index], st.info[index] and st.info[index].tabs[t]
  if not (e and tab) then return end
  chooser_done()
  if not e.server then
    rex.client.queue("session.select", { session_id = e.id, window_id = tab.window_id })
  else
    -- A host's session can't be selected directly; make the tab active
    -- there, then step to the session.
    rex.server(e.server).call("session.focus_window", { session_id = e.id, window_id = tab.window_id })
    go_to_index(st.ctx, st.list, st.last_local, index)
  end
end

local function cursor_to(st, match)
  for r, x in ipairs(chooser_rows(st)) do
    if match(x) then st.cursor = r; return end
  end
end

local function chooser_key(key, n)
  local st = chooser
  if not st then rex.client.queue("client.mode.exit"); return end
  local rows = chooser_rows(st)
  local row = rows[st.cursor]

  if key == "down" or key == "up" then
    -- Wrap around at either end, as tmux choose-tree does.
    if key == "down" then st.cursor = st.cursor % #rows + 1
    else st.cursor = (st.cursor - 2) % #rows + 1 end
    -- Landing on a collapsed host opens it, so its sessions show at once.
    local landed = rows[st.cursor]
    if landed and landed.kind == "host" then st.expanded[host_key(landed.host)] = true end
  elseif key == "expand" and row then
    if row.kind == "host" then
      st.expanded[host_key(row.host)] = true
    elseif row.kind == "session" then
      ensure_full(st, row.index)
      st.open_sessions[row.index] = true
    else
      return open_tab(st, row.index, row.tab)
    end
  elseif key == "collapse" and row then
    if row.kind == "tab" or (row.kind == "session" and st.open_sessions[row.index]) then
      st.open_sessions[row.index] = nil
      cursor_to(st, function(x) return x.kind == "session" and x.index == row.index end)
    else
      st.expanded[host_key(row.host)] = nil
      cursor_to(st, function(x) return x.kind == "host" and x.host == row.host end)
    end
  elseif key == "enter" and row then
    if row.kind == "host" then
      local k = host_key(row.host)
      st.expanded[k] = (not st.expanded[k]) or nil
    elseif row.kind == "session" then
      return open_session(st, row.index)
    else
      return open_tab(st, row.index, row.tab)
    end
  elseif key == "number" then
    return open_session(st, n)
  elseif key == "tree" then
    chooser_done()
    rex.client.queue("pane.go_to")
    return
  elseif key == "close" then
    return chooser_done()
  end
  chooser_draw(st)
end

rex.action{
  name = "choose_session",
  title = "Choose Session (tmux style)",
  run = function(ctx, args)
    chooser_close()
    if not ctx.session_id then
      rex.log("info", "choose_session: no session in ctx, using the palette; ctx=" .. rex.json.encode(ctx))
      return pick_with_palette(ctx)
    end
    local list, last_local = all_sessions(ctx)
    renumber_sessions(ctx, list)
    local st = {
      ctx = ctx, server = ctx.server, session_id = ctx.session_id,
      list = list, last_local = last_local, hosts = known_hosts(),
      expanded = { [host_key(ctx.server)] = true }, open_sessions = {},
      info = {}, full = {}, cursor = 1, top = 1, cols = 120, rows = 36,
    }
    -- Tab counts for every session, and the full preview of the current one.
    local all, current = {}, nil
    for i, e in ipairs(list) do
      table.insert(all, i)
      if is_current(ctx, e) then current = i end
    end
    load_sessions(st, all, {})
    if current then ensure_full(st, current) end
    cursor_to(st, function(x) return x.kind == "session" and x.index == current end)
    -- The pane opens blank; the first frame is drawn once the app has given
    -- it its real size, so it doesn't jump from a guessed size.
    local r, err = api_for(st.server).call("session.new_layer", {
      session_id = st.session_id,
      bounds = { 0.01, 0.02, 0.98, 0.96 },
      focus = true, -- an unfocused pane is drawn dimmed
      layout = { block = {
        flavor = "com.superlogical.terminal.shell",
        label = "세션 선택",
        options = {
          shell = "none",
          command = { "sh", "-c", "stty raw -echo; printf '%s' \"$1\"; exec cat", "sh", "\27[?25l\27[2J" },
          exit = { on_completion = false },
        },
      } },
    })
    if not r then
      rex.log("warn", "choose_session: could not open the chooser: " .. tostring(err))
      return pick_with_palette(ctx)
    end
    st.layer, st.block = r.layer_id, r.block_ids[1]
    chooser = st
    -- A new terminal starts at 80x24 until the app sizes it.
    for _ = 1, 20 do
      rex.exec({ "sleep", "0.03" })
      local c, rows = block_size(st.server, st.session_id, st.block)
      if c and not (c == 80 and rows == 24) then break end
    end
    if chooser == st then chooser_draw(st) end
    rex.client.queue("client.mode.enter", { name = "choose" })
  end,
}

-- One action per key, so Rex's mode popup (one row per binding, by action
-- title) reads as the chooser's key help. Only the keys the chooser needs are
-- bound: no arrow-key duplicates, and no digits (cmd+1-9 opens session N).
-- escape stays bound: left unbound, it would leave the mode with the
-- chooser still open.
local CHOOSER_KEYS = {
  { name = "choose_down", title = "아래로", key = "down", keys = { "j" } },
  { name = "choose_up", title = "위로", key = "up", keys = { "k" } },
  { name = "choose_expand", title = "펼치기 / 탭 열기", key = "expand", keys = { "l" } },
  { name = "choose_collapse", title = "접기", key = "collapse", keys = { "h" } },
  { name = "choose_enter", title = "열기", key = "enter", keys = { "enter" } },
  { name = "choose_tree", title = "탭·pane 트리로", key = "tree", keys = { "w" } },
  { name = "choose_close", title = "닫기", key = "close", keys = { "q", "escape" } },
}
rex.mode("choose", { exclusive = true })
for _, a in ipairs(CHOOSER_KEYS) do
  rex.action{ name = a.name, title = a.title, category = "세션 선택", run = function() chooser_key(a.key, a.n) end }
  for _, k in ipairs(a.keys) do rex.bind("choose/" .. k, a.name) end
end

-- tmux-style pickers (prefix s = choose session, prefix w = choose tree)
rex.bind("ctrl+b>s", "choose_session")
rex.bind("ctrl+b>w", "pane.go_to")
