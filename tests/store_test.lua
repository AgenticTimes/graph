-- store: 索引读写/绑定/删除/列表
local h = dofile(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/helpers.lua")
package.path = "lua/?.lua;" .. package.path
local store = require("logic-graph.store")
store._reset(h.tempdir())

local dir = store.project_dir("/tmp/lg_test_proj")

store.bind("loadState", "internal", "loadstate-recovery", dir)
store.bind("loadState", "context", "device-state-lifecycle", dir)
store.bind("createFreshLedger", "context", "device-state-lifecycle", dir) -- 公用同一张图
h.assert_eq(#store.graphs_for("loadState", "internal", dir), 1, "internal 绑定")
h.assert_eq(#store.graphs_for("createFreshLedger", "context", dir), 1, "公用图绑定到第二个函数")

-- 重复绑定去重
store.bind("loadState", "internal", "loadstate-recovery", dir)
h.assert_eq(#store.graphs_for("loadState", "internal", dir), 1, "重复绑定去重")

-- 图源码读写
store.write_graph("loadstate-recovery", { "flowchart TD", "  A --> B" }, dir)
h.assert_eq(store.read_graph("loadstate-recovery", dir)[2], "  A --> B", "图源码往返")
h.assert_eq(store.read_graph("nope", dir), nil, "缺失图返回 nil")

-- 持久化(新句柄重读)
local again = store.read_index(dir)
h.assert_truthy(again.loadState and again.loadState.context, "索引落盘")

-- 解绑
store.unbind("loadState", "context", "device-state-lifecycle", dir)
h.assert_eq(#store.graphs_for("loadState", "context", dir), 0, "解绑 context")
h.assert_eq(#store.graphs_for("createFreshLedger", "context", dir), 1, "解绑不影响其他函数")

-- delete_graph: 文件与引用都清
store.bind("updateCheckpoint", "internal", "loadstate-recovery", dir)
store.delete_graph("loadstate-recovery", dir)
h.assert_eq(store.read_graph("loadstate-recovery", dir), nil, "删图删文件")
h.assert_eq(#store.graphs_for("loadState", "internal", dir), 0, "删图清 loadState 引用")
h.assert_eq(#store.graphs_for("updateCheckpoint", "internal", dir), 0, "删图清 updateCheckpoint 引用")
h.assert_eq(store.read_index(dir).loadState, nil, "空 entry 清理")

-- list
store.bind("f1", "internal", "graph-a", dir)
store.bind("f2", "internal", "graph-a", dir)
store.bind("f1", "context", "graph-b", dir)
local list = store.list(dir)

h.assert_eq(#list, 3, "list 数量(device 还被 createFreshLedger 引用)")
local ga
for _, it in ipairs(list) do
  if it.name == "graph-a" then
    ga = it
  end
end
h.assert_truthy(ga, "graph-a 在列表")
h.assert_eq(#ga.funcs, 2, "graph-a 两个函数引用")

print("OK store_test")
