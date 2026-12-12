-- genlog 虚线过程框 + 超时; adjust 流程; view e 键
package.path = "lua/?.lua;lua/?/init.lua;" .. package.path
local h = dofile(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/helpers.lua")
local store = require("logic-graph.store")
store._reset(h.tempdir())
local genlog = require("logic-graph.genlog")
local lg = require("logic-graph").setup()

vim.fn.mkdir("/tmp/lg_gen_t", "p")
vim.fn.chdir("/tmp/lg_gen_t")
local dir = store.project_dir("/tmp/lg_gen_t")
vim.api.nvim_buf_set_lines(0, 0, -1, false, { "func alpha() {}" })
vim.api.nvim_win_set_cursor(0, { 1, 5 })

-- 1) 过程框: append_json 解析 NDJSON 工具调用
local stdout_cb, on_exit, prompt2
genlog.start(60000, function() end)
local sys_calls = 0
vim.system = function(cmd, opts, cb)
  sys_calls = sys_calls + 1
  if sys_calls == 1 then
    stdout_cb = opts.stdout
    on_exit = cb
  else
    prompt2 = cmd[#cmd]
  end
  return { kill = function() end }
end
-- JSON 事件流(分两块模拟半行)
genlog.append_json('{"type":"message_end","message":{"role":"assistant","content":[{"type":"toolCall","name":"codegraph_explore","arguments":{"query":"loadState"}}]}}\n{"type":"message_end","mess')
genlog.append_json('age":{"role":"toolResult","content":[{"type":"text","text":"found 5 symbols"}]}}\n')
vim.wait(50)
local ns = vim.api.nvim_create_namespace("logic-graph-gen")
local details = vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true })
local all = ""
for _, row in ipairs(details[1][4].virt_lines) do
  for _, seg in ipairs(row) do
    all = all .. (seg[1] or "")
  end
end
h.assert_truthy(all:find("⚙ codegraph_explore loadState"), "工具调用已展示(query 直显)")
-- 提取围栏: JSON 转义串里的 mermaid
local escaped = '{"type":"message_end","message":{"role":"assistant","content":[{"type":"text","text":"ok\\n```mermaid\\nflowchart TD\\n  A --> B\\n```"}]}}\n'
local body = lg.extract_mermaid(escaped)
h.assert_truthy(body and body:find("flowchart TD"), "JSON 转义围栏提取")
genlog.stop()
h.assert_eq(#vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, {}), 0, "stop 清框")

-- 2) 生成全流程(stub vim.system): 落库 + e 键调整
local stdout_cb, on_exit, prompt2
local sys_calls = 0
vim.system = function(cmd, opts, cb)
  sys_calls = sys_calls + 1
  if sys_calls == 1 then
    stdout_cb = opts.stdout
    on_exit = cb
  else
    prompt2 = cmd[#cmd]
  end
  return { kill = function() end }
end
lg.generate("internal")
-- "思考中…")
on_exit({ code = 0, stdout = "```mermaid\nflowchart TD\n  A --> B\n```", stderr = "" })
vim.wait(100)
h.assert_truthy(store.read_graph("alpha-internal", dir), "生成落库")

-- 浮窗打开 → e 键回调进 adjust
local fzinput
vim.ui.input = function(o, cb)
  fzinput = cb
end
-- 模拟 view 的 on_edit
local view = require("logic-graph.view")
lg.show_graph("alpha-internal", "alpha")
-- 找 e 键映射: 直接调用 adjust
lg.adjust("alpha-internal")
h.assert_truthy(fzinput, "adjust 弹输入框")
fzinput("给 B 加错误分支")
vim.wait(50)
h.assert_truthy(prompt2:find("给 B 加错误分支", 1, true), "调整指令进 prompt")
h.assert_truthy(prompt2:find("flowchart TD", 1, true), "prompt 带原图")

print("OK genlog_test")
os.exit(0)
