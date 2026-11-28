-- Rex keymap, kept close to modules/ai/herdr.nix: ctrl+space prefix, plus
-- ctrl+hjkl that moves through nvim splits and Rex panes as one grid.
local TERM = "com.superlogical.terminal"
local P = "ctrl+space>"

-- Filled in by modules/rex.nix with store paths (see rexInit there).
local REX = "@rex@"
local LIST_PROJECTS = "@listProjects@"

local DIRS = { h = "left", j = "down", k = "up", l = "right" }

-- nix-wrapped programs can show up as ".nvim-wrapped"
local function base_name(s)
  local name = ((s or ""):match("[^/]*$") or ""):gsub("^%.", ""):gsub("%-wrapped_?$", "")
  return name
end

local VIM = { vim = true, nvim = true }

local function pane_is_vim(ctx)
  local p = rex.block.call(TERM, "process", { block_id = ctx.block_id })
  if p == nil then
    -- Unknown pane: hand the key over so nvim splits keep working.
    return true
  end
  local fg = p.foreground
  return fg ~= nil and (VIM[base_name(fg.name)] or VIM[base_name(fg.argv0)]) == true
end

-- pane.send_key goes back through the keymap, so it can't send a key that is
-- bound here; write the control byte straight into the pane instead. Returns
-- whether it could, which is false if the pane is not a terminal.
local function write_to_pane(ctx, data)
  local ok, res = pcall(rex.block.call, TERM, "write", { block_id = ctx.block_id, data = data })
  return ok and res ~= nil
end

-- Keys are bound to actions, not Lua functions: a session on another host gets a
-- function's key raw, because only that host's own server could run the function.
-- The app runs our actions on sessions of any host. An action can't hand its key
-- over, so it writes the byte itself.
rex.action({
  name = "send_byte",
  title = "Send a Control Byte to the Pane",
  args = { data = "string" },
  repeats = true,
  run = function(ctx, args)
    write_to_pane(ctx, args.data)
  end,
})

-- Moves focus and returns whether it moved: with no pane that way, the call
-- succeeds and the session's revision stays the same.
local function move_focus(dir)
  local view = rex.session.view({})
  local result = rex.session.focus_direction({ direction = dir })
  return view == nil or result == nil or result.revision ~= view.revision
end

-- Past the left-most pane, ctrl+h enters sidebar mode, where j/k switch tabs.
-- The mode never shows or hides the sidebar itself: Rex can only toggle it and
-- can't say whether it is shown.

-- The pane whose nvim got the last ctrl+h, and the app it came from.
local nvim_block, nvim_client

-- nvim (smart-splits) gets the control byte, moves between its splits and calls
-- nav_left_edge (left) or `rex focus` (other directions) at its edge.
local BYTES = { left = "\8", down = "\10", up = "\11", right = "\12" }

rex.action({
  name = "nav",
  title = "Focus Direction, or Sidebar Mode at the Left Edge",
  args = { direction = "string" },
  repeats = true,
  run = function(ctx, args)
    local dir = args.direction
    if pane_is_vim(ctx) then
      if dir == "left" then
        nvim_block, nvim_client = ctx.block_id, ctx.client_id
      end
      if write_to_pane(ctx, BYTES[dir]) then
        return
      end
    end
    if not move_focus(dir) and dir == "left" then
      rex.client.queue("client.mode.enter", { name = "sidebar" })
    end
  end,
})

-- nvim's smart-splits runs this with `rex do` at its left edge. The mode has to
-- open in the app that sent the key, which `rex do` doesn't know, so nav remembers
-- it. Needs Remote Control turned on in that app.
rex.action({
  name = "nav_left_edge",
  title = "Focus Left from nvim, or Sidebar Mode at the Left Edge",
  run = function(ctx)
    local block, client = nvim_block, nvim_client
    nvim_block, nvim_client = nil, nil -- one key press opens the mode once
    if move_focus("left") then
      return
    end
    if client == nil or block ~= ctx.block_id then
      error("no app sent ctrl+h to this pane", 0)
    end
    local _, err = rex.call("client.perform", {
      client_id = client,
      action = "client.mode.enter",
      args = { name = "sidebar" },
      session_id = ctx.session_id,
      block_id = ctx.block_id,
    })
    if err ~= nil then
      error(err, 0)
    end
  end,
})

for key, dir in pairs(DIRS) do
  rex.bind("ctrl+" .. key, "nav", { direction = dir })
  rex.bind(P .. key, "pane.focus", { direction = dir })
end

rex.mode("sidebar", { exclusive = true })
rex.bind("sidebar/j", "client.tab.next")
rex.bind("sidebar/k", "client.tab.previous")
rex.bind("sidebar/shift+j", "session.next")
rex.bind("sidebar/shift+k", "session.previous")
rex.bind("sidebar/ctrl+h", "client.sidebar.toggle")
rex.bind("sidebar/ctrl+l", "client.mode.exit")
rex.bind("sidebar/enter", "client.mode.exit")

-- ctrl+hjkl always move outside nvim, so ctrl+alt+k/l are the way to send the
-- shell's kill-to-end-of-line and clear-screen. ctrl+alt+h/j still move panes.
rex.bind("ctrl+alt+h", "pane.focus", { direction = "left" })
rex.bind("ctrl+alt+j", "pane.focus", { direction = "down" })
rex.bind("ctrl+alt+k", "send_byte", { data = "\11" }) -- ^K
rex.bind("ctrl+alt+l", "send_byte", { data = "\12" }) -- ^L

-- Press the prefix twice to send it (^@) to the terminal.
rex.bind(P .. "ctrl+space", "send_byte", { data = "\0" })

-- Panes
rex.bind(P .. "v", "pane.split", { direction = "right" })
rex.bind(P .. "shift+\\", "pane.split", { direction = "right" }) -- |
rex.bind(P .. "-", "pane.split", { direction = "down" })
rex.bind(P .. "z", "pane.zoom")
rex.bind(P .. "x", "pane.close")
rex.bind(P .. "=", "pane.balance")

-- Tabs
rex.bind(P .. "c", "client.tab.new")
rex.bind(P .. "shift+j", "client.tab.next") -- tabs sit vertically in the sidebar
rex.bind(P .. "shift+k", "client.tab.previous")
rex.bind(P .. ",", "client.tab.rename")
rex.bind(P .. "shift+t", "client.tab.rename")

-- Sessions (herdr workspaces)
rex.bind(P .. "s", "session.switch")
rex.bind(P .. "w", "session.switch")
rex.bind(P .. "shift+n", "session.new")
rex.bind(P .. "n", "session.next")
rex.bind(P .. "p", "session.previous")
rex.bind(P .. "shift+9", "session.previous") -- ( and ) as in tmux
rex.bind(P .. "shift+0", "session.next")
rex.bind(P .. "shift+4", "session.rename") -- $ as in tmux

rex.action({
  name = "goto_session",
  title = "Go to Session by Number",
  args = { index = "integer" },
  run = function(_, args)
    local list, err = rex.call("session.list")
    if err ~= nil then
      error(err, 0)
    end
    local s = list.sessions[args.index]
    if s then
      rex.client.queue("session.select", { session_id = s.session_id })
    end
  end,
})

for i = 1, 9 do
  rex.bind(P .. i, "goto_session", { index = i })
end

-- herdr's prefix+y popup opens in a floating pane over the window. Rex closes the
-- layer when the command exits, but then focuses another pane and leaves zoom
-- cleared, so the wrapper refocuses the pane and re-zooms before it exits.
local POPUP_RESTORE = [[
pane=$1 zoomed=$2
shift 2
"$@"
rex focus "$pane" >/dev/null 2>&1
[ -z "$zoomed" ] || rex zoom "$zoomed" --on >/dev/null 2>&1
]]

local function block_window(session_id, block_id)
  local view, err = rex.call("session.view", { session_id = session_id })
  if err ~= nil then
    error(err, 0)
  end
  for _, window in ipairs(view.windows) do
    for _, layer in ipairs(window.layers) do
      for _, block in ipairs(layer.blocks) do
        if block.block_id == block_id then
          return window
        end
      end
    end
  end
end

local function float_popup(ctx, command)
  local window = block_window(ctx.session_id, ctx.block_id) or {}
  local argv = { "sh", "-c", POPUP_RESTORE, "sh", ctx.block_id, window.zoomed_block_id or "" }
  for _, arg in ipairs(command) do
    argv[#argv + 1] = arg
  end
  local _, err = rex.session.new_layer({
    window_id = window.window_id,
    bounds = { 0.1, 0.15, 0.8, 0.7 },
    focus = true,
    layout = rex.layout.block({
      flavor = "com.superlogical.terminal.shell",
      options = { command = argv },
    }),
  })
  if err ~= nil then
    error(err, 0)
  end
end

-- Pick a URL, path or hash from the pane: enter copies it, tab types it into the pane
rex.action({
  name = "hints",
  title = "Copy or Type a Hint from the Pane",
  run = function(ctx)
    float_popup(ctx, { "rex-hints", ctx.block_id })
  end,
})
rex.bind(P .. "y", "hints")

-- prefix+f: pick a project (herdr's list, from rex-list-projects) in the command
-- palette, then switch to a session that already has a terminal there, or start one.

local function basename(path)
  return path:match("[^/]+$") or path
end

-- Session -> its blocks. An action's stream isn't attached to any session, so
-- list_blocks fails with "stream is not attached" until it attaches; detach again
-- only from sessions this call attached to.
local function session_blocks(session_id)
  local blocks, err = rex.call("session.list_blocks", { session_id = session_id })
  if err == nil then
    return blocks.blocks or {}
  end
  local _, aerr = rex.call("session.attach", { session_id = session_id })
  if aerr ~= nil then
    rex.log("warn", "projects: session.attach: " .. tostring(aerr))
    return {}
  end
  blocks, err = rex.call("session.list_blocks", { session_id = session_id })
  local list = err == nil and blocks.blocks or {}
  if err ~= nil then
    rex.log("warn", "projects: session.list_blocks: " .. tostring(err))
  end
  return list, function()
    rex.call("session.detach", { session_id = session_id })
  end
end

-- Directory -> session, for every terminal in every session. Neither session.list nor
-- session.view carries a cwd, so ask each terminal block for its pwd.
local function project_sessions()
  local open = {}
  local list, err = rex.call("session.list")
  if err ~= nil then
    rex.log("warn", "projects: session.list: " .. tostring(err))
    return open
  end
  for _, s in ipairs(list.sessions or {}) do
    local blocks, detach = session_blocks(s.session_id)
    for _, b in ipairs(blocks) do
      if b.creator_name == TERM then
        local r = rex.call("block.method", { session_id = s.session_id, block_id = b.block_id, method = "pwd" })
        if r and r.pwd then
          -- a file://host/path URL
          local dir = r.pwd:gsub("^file://[^/]*", ""):gsub("%%(%x%x)", function(h)
            return string.char(tonumber(h, 16))
          end)
          open[dir] = open[dir] or s
        end
      end
    end
    if detach then
      detach()
    end
  end
  return open
end

local function exec_ok(argv)
  local r, err = rex.exec(argv, { timeout = 15 })
  if r == nil then
    error(argv[1] .. ": " .. tostring(err), 0)
  end
  if not r.ok then
    error(argv[1] .. " failed: " .. r.stderr, 0)
  end
  return r.stdout
end

rex.action({
  name = "projects",
  title = "Open or Switch to a Project Session",
  run = function()
    if rex.ui == nil then
      -- A server older than control API revision 17 has no prompts.
      error("projects: this Rex server has no rex.ui; run Restart Server… from the command palette", 0)
    end
    local home = os.getenv("HOME") or ""
    local open = project_sessions()
    -- Projects with a session first, as in herdr's ● marks; each group stays sorted.
    local items, closed = {}, {}
    for dir in exec_ok({ LIST_PROJECTS }):gmatch("[^\n]+") do
      local shown = dir
      if home ~= "" and dir:sub(1, #home + 1) == home .. "/" then
        shown = "~" .. dir:sub(#home + 1)
      end
      local s = open[dir]
      if s then
        items[#items + 1] = { id = dir, title = shown, icon = "terminal", detail = s.label }
      else
        closed[#closed + 1] = { id = dir, title = shown, icon = "folder" }
      end
    end
    for _, item in ipairs(closed) do
      if #items >= 2000 then -- rex.ui.pick's limit
        break
      end
      items[#items + 1] = item
    end

    local dir, why, detail = rex.ui.pick({
      title = "Open project",
      placeholder = "Filter projects",
      items = items,
    })
    if dir == nil then
      if why ~= "cancelled" then
        rex.log("warn", "projects: " .. why .. " " .. (detail or ""))
      end
      return
    end

    local s = open[dir]
    local session_id = s and s.session_id
    if session_id == nil then
      session_id = rex.json.decode(exec_ok({ REX, "new", basename(dir), "--cwd", dir, "--json" })).session_id
    end
    -- Moves the app that pressed the key; runs once this action returns.
    rex.client.queue("session.select", { session_id = session_id })
  end,
})
rex.bind(P .. "f", "projects")

-- Recording with asciinema through rec (modules/rec.nix). prefix+a records the
-- whole session: it asks for a name and leaves it in a marker
-- (~/rec/.rex/<session>). Nothing is typed into any pane: each fish in the
-- session starts `rec --rex` at its next prompt (rec.fish), so a pane already at
-- a prompt starts on the next Enter and new panes start right away. rec reads
-- the name from the marker, so it never shows on screen; recording panes are
-- labelled just "R" and the session label gets an "R " prefix. prefix+a again
-- stops new prompts from recording; running ones record until their shell exits.
-- The palette's "Record This Pane…" does the same for one pane.
local REC_MARKS = (os.getenv("HOME") or "") .. "/rec/.rex"

local function ask_name(title)
  local name, why, detail = rex.ui.input({
    title = title,
    placeholder = "customer/host or topic",
    confirm = "Start at next prompt",
  })
  if name == nil and why ~= "cancelled" then
    rex.log("warn", "record: " .. tostring(why) .. " " .. (detail or ""))
  end
  -- An empty answer counts as cancelling.
  if name ~= nil and name:match("%S") == nil then
    return nil
  end
  return name
end

-- A session's or block's marker, holding the recording name for rec --rex.
local function rec_mark(id)
  return REC_MARKS .. "/" .. id:gsub(":", "_")
end

local function write_mark(id, name)
  -- New directories 0700, existing ones keep their mode. Write a temporary
  -- file and rename it, so a pane reaching its prompt never reads a marker
  -- that is still empty.
  exec_ok({
    "/bin/sh",
    "-c",
    'umask 077 && mkdir -p "$1" && t=$(mktemp "$1/.new.XXXXXX") && printf \'%s\\n\' "$3" >"$t" && mv -f "$t" "$2"',
    "sh",
    REC_MARKS,
    rec_mark(id),
    name,
  })
end

-- A pane marker that is a link to the session's marker: it reads the same
-- name, and stopping the session (removing its marker) leaves it dangling,
-- so a pane that hasn't started yet doesn't start. A pane's own marker
-- ("Record This Pane…") is kept.
local function link_mark(id, session_id)
  exec_ok({
    "/bin/sh",
    "-c",
    '[ -e "$2" ] || { t="$1/.new.$$" && ln -sf "$3" "$t" && mv -f "$t" "$2"; }',
    "sh",
    REC_MARKS,
    rec_mark(id),
    (rec_mark(session_id):gsub("^.*/", "")),
  })
end

local function session_label(session_id)
  local list = rex.call("session.list")
  for _, s in ipairs(list and list.sessions or {}) do
    if s.session_id == session_id then
      return s.label or ""
    end
  end
  return ""
end

-- The session's terminal block ids.
local function session_terminals(session_id)
  local blocks, detach = session_blocks(session_id)
  local ids = {}
  for _, b in ipairs(blocks) do
    if b.creator_name == TERM then
      ids[#ids + 1] = b.block_id
    end
  end
  if detach then
    detach()
  end
  return ids
end

-- Swap the session label through fn; session_blocks attaches the action's
-- stream to the session, which session.set_label needs.
local function relabel_session(session_id, fn)
  local _, detach = session_blocks(session_id)
  local old = session_label(session_id)
  local new = fn(old)
  if new ~= old then
    local _, err = rex.call("session.set_label", { session_id = session_id, label = new })
    if err ~= nil then
      rex.log("warn", "record: session.set_label: " .. tostring(err))
    end
  end
  if detach then
    detach()
  end
end

rex.action({
  name = "record",
  title = "Record This Pane with asciinema…",
  args = { name = "string?" },
  run = function(ctx, args)
    local name = args.name or ask_name("Record pane as")
    if name ~= nil then
      write_mark(ctx.block_id, name)
    end
  end,
})

rex.action({
  name = "record_session",
  title = "Record This Session with asciinema…",
  args = { name = "string?" },
  run = function(ctx, args)
    local sid = ctx.session_id
    local mark = rec_mark(sid)
    local f = io.open(mark, "r")
    if f then
      f:close()
      local choice = rex.ui.pick({
        title = "This session is recording",
        items = {
          {
            id = "stop",
            title = "Stop recording new panes",
            subtitle = "Panes recording now keep going until their shell exits",
            icon = "clock",
          },
        },
      })
      if choice == "stop" then
        -- Panes that haven't reached a prompt yet hold a link to this
        -- marker, so they don't start either.
        os.remove(mark)
        relabel_session(sid, function(label)
          return label:sub(1, 2) == "R " and label:sub(3) or label
        end)
      end
      return
    end

    local name = args.name or ask_name("Record session as")
    if name == nil then
      return
    end
    write_mark(sid, name)
    -- The open panes also get a one-shot marker (a link to the session's),
    -- which needs only REX_BLOCK in the shell; panes opened later go by the
    -- session marker and REX_SESSION.
    for _, id in ipairs(session_terminals(sid)) do
      link_mark(id, sid)
    end
    relabel_session(sid, function(label)
      return label:sub(1, 2) == "R " and label or "R " .. label
    end)
  end,
})
rex.bind(P .. "a", "record_session")

-- Browse the pane's host and insert a shell-escaped path (Rex's own ctrl+cmd+i)
rex.bind(P .. "i", "pane.insert_path")

-- Resize mode, like nvim's <leader>wr submode
rex.mode("resize", { exclusive = true })
rex.bind(P .. "shift+r", "client.mode.enter", { name = "resize" })
for key, dir in pairs(DIRS) do
  rex.bind("resize/" .. key, "pane.resize", { direction = dir })
  rex.bind("resize/shift+" .. key, "pane.resize", { direction = dir, amount = 15 })
end
rex.bind("resize/=", "pane.balance")
rex.bind("resize/q", "client.mode.exit")
rex.bind("resize/enter", "client.mode.exit")

-- Copy mode (Rex's own shift+cmd+c). Its defaults already cover tmux's
-- copy-mode-vi plus this repo's v/y (hjkl wbe 0^$ HML ^u^d^b^f g G { } / ? n N
-- f F t T ; , o D v V ^v y enter, counts). prefix+esc keeps the whole chord on
-- the Defy's thumbs; prefix+[ stays for tmux/herdr muscle memory.
rex.bind(P .. "esc", "pane.copy_mode.enter")
rex.bind(P .. "[", "pane.copy_mode.enter")
rex.bind(P .. "]", "pane.paste") -- tmux's paste-buffer
-- What tmux's copy-mode-vi table adds on top: space starts a selection, r
-- toggles a block one, ctrl+c leaves, and ctrl+hjkl still move between panes
-- (tmux.conf).
rex.bind("copy/space", "pane.copy_mode.select", { mode = "char" })
rex.bind("copy/r", "pane.copy_mode.select", { mode = "block" })
rex.bind("copy/ctrl+c", "pane.copy_mode.exit")
for key, dir in pairs(DIRS) do
  rex.bind("copy/ctrl+" .. key, "pane.focus", { direction = dir })
end

-- App
rex.bind(P .. "r", "client.config.reload")
rex.bind(P .. "shift+s", "client.settings")
rex.bind(P .. "shift+;", "client.palette.toggle") -- :
