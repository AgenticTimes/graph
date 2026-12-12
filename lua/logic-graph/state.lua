-- 当前会话查看的视图类型(internal/context), <Leader>gt 翻转
local M = { current = "internal" }

function M.flip()
  M.current = M.current == "internal" and "context" or "internal"
  return M.current
end

return M
