local Id = {}

local counters = {}

function Id.Reset()
    counters = {}
end

function Id.Next(prefix)
    local key = prefix or "id"
    counters[key] = (counters[key] or 0) + 1
    return string.format("%s_%d_%d", key, os.time() % 100000, counters[key])
end

return Id
