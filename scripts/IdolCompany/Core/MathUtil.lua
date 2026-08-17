local MathUtil = {}

function MathUtil.Clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

function MathUtil.Round(value)
    return math.floor((tonumber(value) or 0) + 0.5)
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
