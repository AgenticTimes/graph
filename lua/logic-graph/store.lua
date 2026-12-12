-- 存储层: 图索引 + mermaid 源码
-- 位置: stdpath("data")/logic-graph/<项目根哈希>/ —— 本地、不进 git
-- index.json: { [函数名] = { internal = {图名...}, context = {图名...} } }
local M = {}

local base ---@type string|nil

---当前项目数据目录(项目根 = git 顶层或 cwd, 归一化后 sha1 做 key)
function M.project_dir(root)
  root = vim.fs.normalize(root or (vim.fn.getcwd()))
  base = base or (vim.fn.stdpath("data") .. "/logic-graph")
  local key = vim.fn.sha256(root):sub(1, 12)
  local dir = base .. "/" .. key
  vim.fn.mkdir(dir, "p")
  M._root = root
  return dir
end

function M.index_path(dir)
  return (dir or M.project_dir()) .. "/index.json"
end

function M.read_index(dir)
  local f = io.open(M.index_path(dir), "r")
  if not f then
    return {}
  end
  local data = f:read("*a")
  f:close()
  local ok, decoded = pcall(vim.json.decode, data)
  return ok and decoded or {}
end

function M.write_index(index, dir)
  local f = assert(io.open(M.index_path(dir), "w"))
  f:write(vim.json.encode(index))
  f:close()
end

---登记: 函数 func 的 kind 视图挂图 name(去重)
function M.bind(func, kind, name, dir)
  local index = M.read_index(dir)
  local e = index[func] or {}
  local list = e[kind] or {}
  if not vim.tbl_contains(list, name) then
    list[#list + 1] = name
  end
  e[kind] = list
  index[func] = e
  M.write_index(index, dir)
end

---解绑
function M.unbind(func, kind, name, dir)
  local index = M.read_index(dir)
  local e = index[func]
  if not e or not e[kind] then
    return
  end
  local list = vim.tbl_filter(function(n)
    return n ~= name
  end, e[kind])
  e[kind] = list
  M.write_index(index, dir)
end

---函数的 kind 视图挂的图名列表
function M.graphs_for(func, kind, dir)
  local index = M.read_index(dir)
  return (index[func] or {})[kind] or {}
end

---读图源码(同名一个文件)
function M.graph_path(name, dir)
  return (dir or M.project_dir()) .. "/" .. name .. ".mmd"
end

function M.read_graph(name, dir)
  local f = io.open(M.graph_path(name, dir), "r")
  if not f then
    return nil
  end
  local data = f:read("*a")
  f:close()
  return vim.split(data, "\n", { plain = true })
end

function M.write_graph(name, lines, dir)
  local f = assert(io.open(M.graph_path(name, dir), "w"))
  f:write(table.concat(lines, "\n"))
  f:close()
end

---删除图: 文件 + 所有索引引用
function M.delete_graph(name, dir)
  os.remove(M.graph_path(name, dir))
  local index = M.read_index(dir)
  for func, e in pairs(index) do
    for kind, list in pairs(e) do
      e[kind] = vim.tbl_filter(function(n)
        return n ~= name
      end, list)
    end
    if #(e.internal or {}) == 0 and #(e.context or {}) == 0 then
      index[func] = nil
    end
  end
  M.write_index(index, dir)
end

---图库全量(列表视图用): { {name=, funcs={{func=,kind=}...}} }
function M.list(dir)
  local index = M.read_index(dir)
  local by_name = {}
  for func, e in pairs(index) do
    for kind, names in pairs(e) do
      for _, n in ipairs(names) do
        local item = by_name[n]
        if not item then
          item = { name = n, funcs = {} }
          by_name[n] = item
        end
        item.funcs[#item.funcs + 1] = { func = func, kind = kind }
      end
    end
  end
  local out = {}
  for _, item in pairs(by_name) do
    out[#out + 1] = item
  end
  table.sort(out, function(a, b)
    return a.name < b.name
  end)
  return out
end

---测试隔离
function M._reset(base_dir)
  base = base_dir
end

return M
