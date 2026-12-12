-- 光标所在函数名解析: treesitter 优先, 正则兜底
local M = {}

---声明节点类型 → 名字段位置
local NODE_TYPES = {
  function_declaration = true, -- go/lua: func name() {}
  method_declaration = true, -- go: func (s *T) Name()
  function_definition = true, -- lua/nix: local function / x = function
  function_item = true, -- rust/ts: function name()
  method_definition = true, -- js/ts: class { name() {} }
  function_signature = true,
}

---从声明节点提取函数名(field "name"/"declarator"/首 identifier 子节点)
local function decl_name(node)
  for _, field in ipairs({ "name", "declarator" }) do
    local n = node:field(field)
    if n and n[1] then
      return vim.treesitter.get_node_text(n[1], 0)
    end
  end
  -- 兜底: 声明行里第一个 identifier 子节点
  for child in node:iter_children() do
    if child:type() == "identifier" then
      return vim.treesitter.get_node_text(child, 0)
    end
  end
  return nil
end

---光标处函数名(方法名/函数名); treesitter 失败用行首正则
function M.at_cursor()
  local ok, node = pcall(vim.treesitter.get_node)
  if ok and node then
    local cur = node
    while cur do
      if NODE_TYPES[cur:type()] then
        local name = decl_name(cur)
        if name and name ~= "" then
          return name, cur
        end
      end
      cur = cur:parent()
    end
  end
  -- 正则兜底(go/lua 常见形态)
  local line = vim.api.nvim_get_current_line()
  return line:match("func%s+%b()%s+([%w_]+)")
    or line:match("func%s+([%w_]+)")
    or line:match("function%s+([%w_:%.]+)")
    or line:match("local%s+function%s+([%w_]+)")
    or line:match("(%w+)%s*=%s*function")
end

---函数声明节点的源码行范围 [start0, end0](含)
function M.range(node)
  if not node then
    return nil
  end
  local a, _, b = node:range()
  return a, b
end

return M
