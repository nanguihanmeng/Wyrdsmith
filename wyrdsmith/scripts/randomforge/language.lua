local M = {}
local english = false

function M.Configure(value)
    english = value == "en"
end

function M.IsEnglish()
    return english
end

function M.Text(zh, en)
    return english and en or zh
end

return M
