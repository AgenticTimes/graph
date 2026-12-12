-- logic-graph.nvim 入口
local store = require("logic-graph.store")
local funcname = require("logic-graph.funcname")
local view = require("logic-graph.view")
local genlog = require("logic-graph.genlog")

local M = {}

---光标函数的 kind 视图: 直接展示(多图弹列表占位)
function M.show_at_cursor(kind)
  kind = kind == "context" and "context" or "internal"
  local func = funcname.at_cursor()
  if not func then
    vim.notify("logic-graph: 光标不在函数内", vim.log.levels.WARN)
    return
  end
  local names = store.graphs_for(func, kind)
  if #names == 0 then
    vim.notify(("logic-graph: %s 还没有 %s 图（用 :LogicGraphGen %s 生成）"):format(func, kind, kind))
    return
  end
  if #names == 1 then
    M.show_graph(names[1], func)
    return
  end
  vim.ui.select(names, { prompt = "查看哪张图?" }, function(n)
    if n then
      M.show_graph(n, func)
    end
  end)
end

function M.show_graph(name, hl_word)
  local lines = store.read_graph(name)
  if not lines then
    vim.notify("logic-graph: 图不存在 " .. name, vim.log.levels.WARN)
    return
  end
  view.show(name, lines, {
    hl_word = hl_word,
    on_edit = function() M.adjust(name) end,
    on_delete = function()
      store.delete_graph(name)
      vim.notify("logic-graph: 已删除 " .. name, vim.log.levels.INFO)
    end,
  })
end

---失败日志: 追加到 stdpath("cache")/logic-graph.log
local function faillog(...)
  local log = vim.fn.stdpath("cache") .. "/logic-graph.log"
  local f = io.open(log, "a")
  if f then
    f:write(os.date("%Y-%m-%d %H:%M:%S ") .. table.concat({ ... }, " ") .. "\n")
    f:close()
  end
end

---从 pi --mode json 的 NDJSON 输出提取最后一个 assistant text 中的 mermaid 围栏
function M.extract_mermaid(ndjson)
  local last_text ---@type string
  for line in (ndjson .. "\n"):gmatch("(.-)\n") do
    if line:match("%S") then
      local ok, e = pcall(vim.json.decode, line)
      if ok and type(e) == "table" and e.type == "message_end" and e.message and e.message.role == "assistant" and e.message.content then
        for _, c in ipairs(e.message.content) do
          if c.type == "text" and c.text and #c.text > 0 then
            last_text = c.text
          end
        end
      end
    end
  end
  local src = last_text or ndjson
  return src:match("```mermaid\r?\n(.-)```") or src:match("```\r?\n(.-)```")
end

---AI 生成(kind=internal/context): pi -p 异步, 让 pi 自己用 codegraph 读代码
---stdout 实时流进右下角日志浮窗
function M.generate(kind)
  kind = kind == "context" and "context" or "internal"
  local func = funcname.at_cursor()
  if not func then
    vim.notify("logic-graph: 光标不在函数内", vim.log.levels.WARN)
    return
  end
  local dir = store.project_dir()
  -- 用 buffer 文件的 git 根作 pi 工作目录, 防止 nvim cwd 不在项目根
  local bufname = vim.api.nvim_buf_get_name(0)
  local root = (bufname ~= "" and vim.fs.root(bufname, { ".git" })) or vim.fn.getcwd()

  local prompt
  if kind == "internal" then
    prompt = table.concat({
      ('In this repo, run `codegraph explore "%s"` (or read files with your tools) to get the COMPLETE source'):format(func),
      "of the function named `" .. func .. "` (pick the definition under the current working directory, not sibling repos).",
      "Then produce ONE mermaid flowchart (flowchart TD) of its internal logic:",
      "- diamond decision nodes for every branch point",
      "- every error branch explicitly shown, edge labels with conditions",
      "- function/step names as node identifiers",
      "Output ONLY a ```mermaid fenced block, no prose.",
    }, "\n")
  else
    prompt = table.concat({
      ('In this repo, run `codegraph explore "%s"` to find all callers of function `%s`.'):format(func, func),
      "Trace callers upward to the entry point and produce ONE mermaid flowchart (flowchart TD) of the",
      "whole call chain this function belongs to, one node per function in the chain, edge labels with conditions.",
      "Output ONLY a ```mermaid fenced block, no prose.",
    }, "\n")
  end

  local name = func .. "-" .. kind
  local timeout_ms = 600000 -- 10 分钟强杀
  local proc
  genlog.start(timeout_ms, function()
    if proc then
      pcall(function() proc:kill("sigkill") end)
    end
    genlog.stop()
    vim.notify("logic-graph: 生成超时(" .. (timeout_ms / 1000) .. "s)，已终止", vim.log.levels.ERROR)
  end)
  vim.notify(("logic-graph: 生成 %s 图 %s…"):format(kind, name), vim.log.levels.INFO)
  proc = vim.system({ "pi", "-p", "--mode", "json", "--no-session", "--tools", "read,grep,mcp__codegraph*", prompt }, { cwd = root, text = true, stdout = function(_, chunk)
      if chunk then
        vim.schedule(function() genlog.append_json(chunk) end)
      end
    end }, function(res)
    vim.schedule(function()
      local timed_out = res.code == 124 or res.code == 137
      local out = res.stdout or ""
      -- pi 非零退出(磁盘瞬满等)也可能已输出完整结果: 先提取围栏再判失败
      local body = M.extract_mermaid(out)
      if not body and (timed_out or res.code ~= 0 or out == "") then
        genlog.stop()
        faillog("generate", name, "code=" .. tostring(res.code), "stderr=" .. tostring(res.stderr):sub(1, 300))
        vim.notify("logic-graph: 生成失败 " .. (timed_out and "超时" or tostring(res.stderr):sub(1, 200)) .. "（详见 :e " .. vim.fn.stdpath("cache") .. "/logic-graph.log）", vim.log.levels.ERROR)
        return
      end
      if not body:match("flowchart") and not body:match("^graph") then
        genlog.stop()
        faillog("generate", name, "输出不含图:", body:sub(1, 300))
        vim.notify("logic-graph: pi 未输出 mermaid 图（详见 logic-graph.log）", vim.log.levels.ERROR)
        return
      end
      local lines = vim.split(body:gsub("\r", ""), "\n", { plain = true })
      while #lines > 0 and lines[1] == "" do
        table.remove(lines, 1)
      end
      while #lines > 0 and lines[#lines] == "" do
        table.remove(lines)
      end
      genlog.stop()
      store.write_graph(name, lines, dir)
      store.bind(func, kind, name, dir)
      vim.notify(("logic-graph: %s 已生成(%d 行) · 浮窗内 e 调整"):format(name, #lines), vim.log.levels.INFO)
      M.show_graph(name, func)
    end)
  end)
end

---浮窗内 e: 输入调整指令 → pi 重画 → 覆盖原图
function M.adjust(name)
  local lines = store.read_graph(name)
  if not lines then
    return
  end
  vim.ui.input({ prompt = "调整指令: " }, function(instruction)
    if not instruction or instruction == "" then
      return
    end
    local dir = store.project_dir()
    local func = name:match("^(.-)%-")
    local prompt = table.concat({
      "Here is a mermaid flowchart. Apply this adjustment and output the FULL revised chart.",
      "Adjustment: " .. instruction,
      "Keep mermaid syntax valid (node text: use parentheses/commas instead of raw `(` `)` inside [] ).",
      "Output ONLY a ```mermaid fenced block.",
      "", "```mermaid", table.concat(lines, "\n"), "```",
    }, "\n")
    local timeout_ms = 300000
    local proc
    genlog.start(timeout_ms, function()
      if proc then
        pcall(function() proc:kill("sigkill") end)
      end
      genlog.stop()
      vim.notify("logic-graph: 调整超时，已终止", vim.log.levels.ERROR)
    end)
    proc = vim.system({ "pi", "-p", "--mode", "json", "--no-session", "--tools", "read,grep,mcp__codegraph*", prompt }, { cwd = vim.fn.getcwd(), text = true, stdout = function(_, chunk)
        if chunk then
          vim.schedule(function() genlog.append_json(chunk) end)
        end
      end }, function(res)
      vim.schedule(function()
        local out = res.stdout or ""
        local body = M.extract_mermaid(out)
        if not body and (res.code ~= 0 or out == "") then
          genlog.stop()
          vim.notify("logic-graph: 调整失败 " .. tostring(res.stderr):sub(1, 200), vim.log.levels.ERROR)
          return
        end
        local new_lines = vim.split(body:gsub("\r", ""), "\n", { plain = true })
        while #new_lines > 0 and new_lines[1] == "" do
          table.remove(new_lines, 1)
        end
        while #new_lines > 0 and new_lines[#new_lines] == "" do
          table.remove(new_lines)
        end
        genlog.stop()
        store.write_graph(name, new_lines, dir)
        vim.notify(("logic-graph: %s 已调整(%d 行)"):format(name, #new_lines), vim.log.levels.INFO)
        M.show_graph(name, func)
      end)
    end)
  end)
end

---图库列表: vim.ui.select(v1); fzf 预览后续接
function M.list()
  local items = store.list()
  if #items == 0 then
    vim.notify("logic-graph: 图库为空", vim.log.levels.WARN)
    return
  end
  vim.ui.select(vim.tbl_map(function(x) return x.name end, items), {
    prompt = "logic-graph 图库",
    format_item = function(n)
      local it = items[1]
      for _, x in ipairs(items) do
        if x.name == n then
          it = x
        end
      end
      local tags = {}
      for _, f in ipairs(it.funcs) do
        tags[#tags + 1] = f.func .. ":" .. f.kind:sub(1, 1)
      end
      return n .. "  [" .. table.concat(tags, " ") .. "]"
    end,
  }, function(n)
    if n then
      M.show_graph(n)
    end
  end)
end

---setup: 命令(键位由用户配置绑定)
function M.setup()
  vim.api.nvim_create_user_command("LogicGraphShow", function(o)
    M.show_at_cursor(o.args ~= "" and o.args or "internal")
  end, { nargs = "?" })
  vim.api.nvim_create_user_command("LogicGraphGen", function(o)
    M.generate(o.args ~= "" and o.args or "internal")
  end, { nargs = "?" })
  vim.api.nvim_create_user_command("LogicGraphList", function() M.list() end, {})
  return M
end

M.store = store
M.view = view
M.funcname = funcname
return M
