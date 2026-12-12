-- 生成过程显示: annotate 式虚线框(extmark virt_lines 挂当前行) + 秒数跳动 + 超时
local M = {}

local ns ---@type integer|nil
local st = { mark = nil, buf = nil, lines = {}, t0 = 0, timer = nil, on_timeout = nil }

local function ns_id()
  ns = ns or vim.api.nvim_create_namespace("logic-graph-gen")
  return ns
end

local function elapsed()
  return math.floor((vim.uv.now() - st.t0) / 1000)
end

---画框: 顶=状态+耗时 底=最后活动行; 固定在 start() 时的行, 不跟光标
local function render()
  if not st.buf or not vim.api.nvim_buf_is_valid(st.buf) then
    return
  end
  local W = 72
  local row = st.anchor_row or 0
  local lines = {}
  local function box(txt, hl)
    txt = txt:gsub("\n", " ")
    if vim.fn.strdisplaywidth(txt) > W then
      local n = vim.fn.strchars(txt)
      while n > 1 and vim.fn.strdisplaywidth(vim.fn.strcharpart(txt, 0, n)) > W - 4 do
        n = n - 1
      end
      txt = vim.fn.strcharpart(txt, 0, n) .. "…"
    end
    local tw2 = vim.fn.strdisplaywidth(txt)
    local pad2 = W - 2 - tw2 - 2 -- ┊前2列 + 文本 + ┊后2列
    if pad2 < 0 then
      pad2 = 0
    end
    lines[#lines + 1] = { { "┊ ", "AnnotateBorder" }, { txt .. string.rep(" ", pad2), hl or "Normal" }, { " ┊", "AnnotateBorder" } }
  end
  box(("⏳ pi + codegraph 生成中 … %ds（完成后自动展示）"):format(elapsed()), "AnnotateMeta")
  -- 最后 3 行活动
  local tail = {}
  for i = math.max(1, #st.lines - 2), #st.lines do
    tail[#tail + 1] = st.lines[i]
  end
  if #tail == 0 then
    tail[1] = "（pi 正在推理，尚无输出…）"
  end
  for _, l in ipairs(tail) do
    box(l, "AnnotateAnswer")
  end
  local top = { { "╭─ ", "AnnotateBorder" }, { "📊 logic-graph 生成中", "AnnotateQuestion" } }
  local tw = 3 + vim.fn.strdisplaywidth("📊 logic-graph 生成中") -- ╭─ 前缀 + 标题显示宽
  local pad = W - 2 - tw
  if pad > 0 then
    top[#top + 1] = { " " .. string.rep("┄", pad) .. "╮", "AnnotateBorder" }
  end
  local bottom = { { "╰" .. string.rep("┄", W - 2) .. "╯", "AnnotateBorder" } }
  vim.api.nvim_buf_clear_namespace(st.buf, ns_id(), 0, -1)
  st.mark = vim.api.nvim_buf_set_extmark(st.buf, ns_id(), row, 0, {
    virt_lines = vim.list_extend({ top }, vim.list_extend(lines, { bottom })),
    undo_restore = false,
  })
end

---开启过程框
---@param timeout_ms number 超时强杀
function M.start(timeout_ms, on_timeout)
  M.stop()
  st.buf = vim.api.nvim_get_current_buf()
  st.lines = {}
  st.t0 = vim.uv.now()
  st.anchor_row = math.max(0, vim.api.nvim_win_get_cursor(0)[1] - 1)
  st.on_timeout = on_timeout
  render()
  st.timer = vim.uv.new_timer()
  st.timer:start(1000, 1000, vim.schedule_wrap(function()
    if st.buf and vim.api.nvim_buf_is_valid(st.buf) then
      render()
      if elapsed() * 1000 >= (timeout_ms or 300000) then
        local cb = st.on_timeout
        M.stop()
        if cb then
          cb()
        end
      end
    end
  end))
end

---追加原始输出(攒行, 记录最近 30 行)
function M.append(chunk)
  chunk = (st.pending or "") .. (chunk or ""):gsub("\r", "")
  local parts = vim.split(chunk, "\n", { plain = true })
  st.pending = table.remove(parts) or ""
  for _, l in ipairs(parts) do
    l = l:gsub("^%s+", "")
    if l:match("%S") then
      st.lines[#st.lines + 1] = l:sub(1, 160)
    end
  end
  while #st.lines > 30 do
    table.remove(st.lines, 1)
  end
  render()
end

---追加 pi --mode json 事件流: 解析每行 NDJSON, 提取工具调用/结果为友好文案
function M.append_json(chunk)
  chunk = (st.json_pending or "") .. (chunk or "")
  local parts = vim.split(chunk, "\n", { plain = true })
  st.json_pending = table.remove(parts) or ""
  for _, line in ipairs(parts) do
    if line:match("%S") then
      local ok, e = pcall(vim.json.decode, line)
      if ok and type(e) == "table" then
        local msg = e.type == "message_end" and e.message or nil
        if msg and type(msg.content) == "string" and #msg.content > 0 then
          st.lines[#st.lines + 1] = ("💬 " .. msg.content:gsub("[\n\r]+", " ")):sub(1, 160)
        elseif msg and type(msg.content) == "table" then          for _, c in ipairs(msg.content) do
            if type(c) ~= "table" then
              if c and #tostring(c) > 0 then
                st.lines[#st.lines + 1] = ("💬 " .. tostring(c)):sub(1, 160)
              end
            else
            local txt ---@type string
            if c.type == "toolCall" then
              local arg = ""
              if c.name == "bash" then
                arg = (c.arguments or {}).command or ""
              elseif c.name == "read" or c.name == "edit" or c.name == "write" then
                arg = (c.arguments or {}).path or (c.arguments or {}).file_path or ""
              elseif c.name == "grep" or c.name == "find" then
                arg = (c.arguments or {}).pattern or ""
              elseif (c.arguments or {}).query then
                arg = tostring(c.arguments.query)
              else
                arg = vim.json.encode(c.arguments or {})
              end
              txt = "⚙ " .. c.name .. " " .. tostring(arg):gsub("\n", " ")
            elseif c.type == "text" and c.text and #c.text > 0 then
              txt = "💬 " .. c.text:gsub("[\n\r]+", " ")
            elseif c.type == "thinking" and c.thinking and #c.thinking > 0 then
              txt = "💭 " .. c.thinking:gsub("[\n\r]+", " ")
            end
            if txt then
              st.lines[#st.lines + 1] = txt:sub(1, 160)
            end
            end
          end
        elseif e.type == "message_end" and e.message == nil and msg == nil then
          -- 无 content 的结束事件, 忽略
        end
      end
    end
  end
  while #st.lines > 30 do
    table.remove(st.lines, 1)
  end
  render()
end

function M.stop()
  if st.timer then
    pcall(function() st.timer:stop() st.timer:close() end)
    st.timer = nil
  end
  if st.buf and vim.api.nvim_buf_is_valid(st.buf) and st.mark then
    pcall(vim.api.nvim_buf_del_extmark, st.buf, ns_id(), st.mark)
  end
  st = { mark = nil, buf = nil, lines = {}, t0 = 0, timer = nil, on_timeout = nil }
end

return M
