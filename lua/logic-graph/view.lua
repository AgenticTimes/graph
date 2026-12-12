-- 查看层: 居中浮窗显示 mermaid 源码; q 关闭, gd 跳函数(未来), d 删图
local M = {}

local state = { win = nil, buf = nil, name = nil, close_keys = nil }

function M.is_open()
  return state.win and vim.api.nvim_win_is_valid(state.win)
end

function M.close()
  if M.is_open() then
    pcall(vim.api.nvim_win_close, state.win, true)
  end
  if state.buf and vim.api.nvim_buf_is_valid(state.buf) then
    pcall(vim.api.nvim_buf_delete, state.buf, { force = true })
  end
  state = { win = nil, buf = nil, name = nil, close_keys = nil }
end

---打开图浮窗
---@param name string 图名(标题用)
---@param lines string[] mermaid 源码
---@param opts {hl_word?: string, on_delete?: fun()} 
function M.show(name, lines, opts)
  opts = opts or {}
  M.close()
  local b = vim.api.nvim_create_buf(false, true)
  vim.bo[b].buftype = "nofile"
  vim.bo[b].bufhidden = "wipe"
  vim.api.nvim_buf_set_lines(b, 0, -1, false, lines)

  local width = math.min(90, vim.o.columns - 6)
  local height = math.min(math.max(3, #lines + 2), vim.o.lines - 6)
  local w = vim.api.nvim_open_win(b, true, {
    relative = "editor",
    anchor = "NW",
    row = math.max(0, math.floor((vim.o.lines - height) / 2)),
    col = math.max(0, math.floor((vim.o.columns - width) / 2)),
    width = width,
    height = height,
    style = "minimal",
    border = "rounded",
    title = " 📊 " .. name .. " ",
    title_pos = "center",
    zindex = 150,
  })
  vim.wo[w].wrap = false
  vim.wo[w].cursorline = true
  vim.wo[w].scrolloff = 3

  -- 当前函数节点高亮(图中出现的行)
  if opts.hl_word then
    for i, l in ipairs(lines) do
      if l:find(opts.hl_word, 1, true) then
        vim.api.nvim_buf_add_highlight(b, -1, "Search", i - 1, 0, -1)
      end
    end
  end

  local function close()
    vim.api.nvim_win_hide(w)
  end
  vim.keymap.set("n", "q", M.close, { buffer = b, nowait = true })
  if opts.on_edit then
    vim.keymap.set("n", "e", function()
      M.close()
      opts.on_edit()
    end, { buffer = b, nowait = true })
  end
  if opts.on_delete then
    local on_delete = opts.on_delete
    vim.keymap.set("n", "d", function()
      M.close()
      on_delete()
    end, { buffer = b, nowait = true })
  end

  state = { win = w, buf = b, name = name, close_keys = close }
  return w
end

return M
