-- rexweb: native browser panes for Rex, on WebKit or Chromium.
--
-- Add this to ~/.config/rex/init.lua:
--
--   require("rexweb").setup{}
--
-- Options, with their defaults:
--
--   require("rexweb").setup{
--     key = "shift+cmd+b",   -- open a browser pane; false for no shortcut
--     chromium_key = false,  -- open a Chromium pane; set a key such as "opt+shift+cmd+b"
--     split = "right",       -- right, left, above, or below
--     ratio = 0.5,           -- the share of the split the browser pane gets
--     home = "",             -- the page a new pane opens (also from `rexweb open`, the
--                            -- browser pane's own shortcut, and Undo Close); empty
--                            -- focuses the address bar
--     engine = nil,          -- "webkit" or "chromium"; nil leaves the choice to rexweb-pane
--     undo_key = "shift+cmd+t", -- reopen the pane or tab closed most recently, else
--                               -- Rex's own Undo Close; false for no shortcut
--   }
--
-- engine = "chromium" and the Chromium actions need RexWebChromium.app
-- (./install.sh --with-chromium).

local M = {}

local SHELL = "com.superlogical.terminal.shell"
local APPDIR = "@APPDIR@"
if APPDIR:sub(1, 1) == "@" then APPDIR = os.getenv("HOME") .. "/Applications" end
local APP = APPDIR .. "/RexWeb.app"
local PANE = APP .. "/Contents/Resources/rexweb-pane"

local defaults = {
  key = "shift+cmd+b",
  chromium_key = false,
  split = "right",
  ratio = 0.5,
  home = "",
  undo_key = "shift+cmd+t",
}

local placement = {
  right = { direction = "horizontal", side = "after" },
  left = { direction = "horizontal", side = "before" },
  below = { direction = "vertical", side = "after" },
  above = { direction = "vertical", side = "before" },
}

local function check_engine(engine)
  if engine ~= nil and engine ~= "webkit" and engine ~= "chromium" then
    return nil, "rexweb: engine must be webkit or chromium, not " .. tostring(engine)
  end
  return engine, nil
end

local function pane_block(url, engine)
  local command = { "env", "REXWEB_FOCUS=true" }
  if engine ~= nil then command[#command + 1] = "REXWEB_ENGINE=" .. engine end
  command[#command + 1] = PANE
  command[#command + 1] = url or ""
  return rex.layout.block{
    flavor = SHELL,
    label = "browser",
    options = { command = command },
  }
end

function M.setup(opts)
  opts = opts or {}
  for k, v in pairs(defaults) do
    if opts[k] == nil then opts[k] = v end
  end
  local where = placement[opts.split]
  if where == nil then
    error("rexweb: split must be right, left, above, or below, not " .. tostring(opts.split), 0)
  end
  local _, eng_err = check_engine(opts.engine)
  if eng_err ~= nil then error(eng_err, 0) end

  local function open_split(ctx, url, engine)
    local eng, err = check_engine(engine)
    if err ~= nil then error(err, 0) end
    local split, serr = rex.session.new_split{
      anchor_id = ctx.block_id,
      direction = where.direction,
      side = where.side,
      ratio = where.side == "after" and (1 - opts.ratio) or opts.ratio,
      focus = true,
      layout = pane_block(url or opts.home, eng),
    }
    if serr ~= nil then error(serr, 0) end
    return split
  end

  local function open_tab(url, engine)
    local eng, err = check_engine(engine)
    if err ~= nil then error(err, 0) end
    local w, werr = rex.session.new_window{ layout = pane_block(url or opts.home, eng) }
    if werr ~= nil then error(werr, 0) end
    return w
  end

  rex.action{
    name = "rexweb_open",
    title = "Open Browser Pane",
    description = "Open a browser pane beside this pane.",
    category = "Browser",
    keywords = "browser web webkit safari chromium chrome url page preview localhost",
    args = { url = "string?", engine = "string?" },
    run = function(ctx, args)
      return open_split(ctx, args.url, args.engine or opts.engine)
    end,
  }

  rex.action{
    name = "rexweb_open_tab",
    title = "Open Browser Tab",
    description = "Open a browser pane in a new tab.",
    category = "Browser",
    keywords = "browser web webkit safari chromium chrome url page tab window",
    args = { url = "string?", engine = "string?" },
    run = function(ctx, args)
      return open_tab(args.url, args.engine or opts.engine)
    end,
  }

  rex.action{
    name = "rexweb_open_chromium",
    title = "Open Chromium Pane",
    description = "Open a Chromium browser pane beside this pane.",
    category = "Browser",
    keywords = "browser web chromium chrome devtools url page preview localhost",
    args = { url = "string?" },
    run = function(ctx, args)
      return open_split(ctx, args.url, "chromium")
    end,
  }

  rex.action{
    name = "rexweb_open_chromium_tab",
    title = "Open Chromium Tab",
    description = "Open a Chromium browser pane in a new tab.",
    category = "Browser",
    keywords = "browser web chromium chrome devtools url page tab window",
    args = { url = "string?" },
    run = function(ctx, args)
      return open_tab(args.url, "chromium")
    end,
  }

  if opts.key then
    rex.bind(opts.key, "rexweb_open")
  end
  if opts.chromium_key then
    rex.bind(opts.chromium_key, "rexweb_open_chromium")
  end

  -- The pane script reads this when a pane opens without a URL, so every way
  -- of opening a pane uses the same start page.
  do
    local path = (os.getenv("HOME") or "") .. "/.rexweb/home"
    if opts.home == "" then
      os.remove(path)
    else
      local f = io.open(path, "w")
      if f ~= nil then f:write(opts.home); f:close() end
    end
  end

  -- Shift-Cmd-T in a terminal pane. In a browser pane the app handles it.
  -- RexWeb's own closes are reopened from its dialog; when it has nothing to
  -- reopen, the key does what it always did and asks Rex to undo its close.
  rex.action{
    name = "rexweb_undo",
    title = "Undo Close",
    description = "Reopen the browser pane or tab closed most recently; otherwise undo Rex's last close.",
    category = "Browser",
    keywords = "undo close reopen restore closed tab pane",
    run = function(ctx, args)
      local cli = (os.getenv("HOME") or "") .. "/.local/bin/rexweb"
      local f = io.open(cli, "r")
      if f ~= nil then f:close() else cli = "rexweb" end
      local r = rex.exec({ cli, "undo" }, { timeout = 8 })
      if r ~= nil and r.ok then return true end
      rex.client.queue("session.undo_close")
    end,
  }
  if opts.undo_key then
    rex.bind(opts.undo_key, "rexweb_undo")
  end
end

return M
