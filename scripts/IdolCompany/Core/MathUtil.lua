local MathUtil = {}

function MathUtil.Clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

function MathUtil.Round(value)
    -- Lua 5.4 中 math.floor 对浮点参数返回 float（即使数值为整数），
    -- 而 string.format("%d", ...) 严格要求 integer 类型。
    -- 用 math.tointeger 转回整数类型，避免 "number has no integer representation" 崩溃。
    local rounded = math.floor((tonumber(value) or 0) + 0.5)
    return math.tointeger(rounded) or rounded
end

function MathUtil.Average(list, getter)
    if not list or #list == 0 then return 0 end
    local total = 0
    for _, item in ipairs(list) do
        total = total + (getter and getter(item) or item)
    end
    return total / #list
end

function MathUtil.DeepCopy(source)
    if type(source) ~= "table" then return source end
    local result = {}
    for key, value in pairs(source) do
        result[key] = MathUtil.DeepCopy(value)
    end
    return result
end

function MathUtil.CountKeys(map)
    local count = 0
    if type(map) ~= "table" then return 0 end
    for _ in pairs(map) do count = count + 1 end
    return count
end

function MathUtil.ListFromMap(map)
    local list = {}
    if type(map) ~= "table" then return list end
    for _, value in pairs(map) do
        table.insert(list, value)
    end
    return list
end

return MathUtil
