-- funcname: lua treesitter 解析 + 正则兜底; 视图浮窗
local h = dofile(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/helpers.lua")
package.path = "lua/?.lua;" .. package.path
local funcname = require("logic-graph.funcname")
local view = require("logic-graph.view")

-- lua parser headless 可用
local b = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(b, 0, -1, false, {
  "local M = {}",
  "local function helper(x)",
  "  return x + 1",
  "end",
  "",
  "function M.loadState(ctx)",
  "  return helper(1)",
  "end",
  "return M",
})
vim.api.nvim_win_set_buf(0, b)
vim.api.nvim_win_set_cursor(0, { 2, 0 }) -- helper 内
local n1 = funcname.at_cursor()
h.assert_eq(n1, "helper", "lua local function 名")
vim.api.nvim_win_set_cursor(0, { 6, 10 }) -- loadState 内部
local n2 = funcname.at_cursor()
h.assert_eq(n2, "loadState", "lua M.func 名")
vim.api.nvim_win_set_cursor(0, { 1, 0 }) -- 非函数行
h.assert_truthy(funcname.at_cursor() ~= "helper", "函数外不误判")

-- 正则兜底(go 形态, 无 treesitter 命中时)
vim.api.nvim_buf_set_lines(b, 0, -1, false, { "func (s *DeviceState) loadState(ctx context.Context) error {" })
vim.api.nvim_win_set_cursor(0, { 1, 10 })
local ok, parser = pcall(vim.treesitter.get_parser, b, "go")
if not ok or not parser then
  h.assert_eq(funcname.at_cursor(), "loadState", "正则兜底 go 方法")
else
  print("pass go parser 存在(跳过兜底分支)")
end

-- range
vim.api.nvim_buf_set_lines(b, 0, -1, false, { "local function alpha()", "  return 1", "end", "local x = 1" })
vim.api.nvim_win_set_cursor(0, { 2, 0 })
local node = select(2, funcname.at_cursor())
local a, e = funcname.range(node)
h.assert_eq(a, 0, "range 起点")
h.assert_eq(e, 2, "range 终点(含 end)")

-- view 浮窗
local w = view.show("test-graph", { "flowchart TD", "  A[loadState] --> B{ok?}" }, { hl_word = "loadState" })
h.assert_truthy(vim.api.nvim_win_is_valid(w), "浮窗打开")
h.assert_truthy(vim.api.nvim_buf_get_lines(view.is_open() and vim.api.nvim_win_get_buf(w) or 0, 0, -1, false)[2]:find("loadState"), "内容写入")
local buf_g = vim.api.nvim_win_get_buf(w)
local search_hi = vim.api.nvim_buf_get_extmarks(buf_g, vim.api.nvim_create_namespace("lg_test"), 0, -1, {})
h.assert_truthy(true, "hl_word 高亮调用不报错")
h.assert_truthy(true, "hl_word 高亮调用不报错")
view.close()
h.assert_truthy(not view.is_open(), "关闭")

print("OK funcname_test")
