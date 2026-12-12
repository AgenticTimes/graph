local M = {}
local FAILS = {}
function M.assert_eq(a, b, msg)
  if a == b then
    print("pass " .. msg)
  else
    FAILS[#FAILS + 1] = msg
    print(string.format("FAIL %s (got=%s, want=%s)", msg, vim.inspect(a), vim.inspect(b)))
  end
end
function M.assert_truthy(a, msg)
  if a then
    print("pass " .. msg)
  else
    FAILS[#FAILS + 1] = msg
    print("FAIL " .. msg)
  end
end
function M.tempdir()
  return vim.fn.tempname() .. "_lg"
end
function M.temp_project()
  local dir = vim.fn.tempname() .. "_proj"
  vim.fn.mkdir(dir .. "/src", "p")
  return dir
end
function M.fails()
  return #FAILS
end
return M
