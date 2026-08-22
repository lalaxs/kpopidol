local Support = {}

function Support.FirstAvailableTagId(tags, axis)
    local bucket = tags and tags[axis]
    if type(bucket) ~= "table" then return nil end
    for _, item in ipairs(bucket) do
        if axis == "mood" or (item.count or 0) > 0 then return item.id end
    end
    return nil
end

function Support.StaffByJob(sim, job)
    local list = {}
    for _, staff in pairs(sim.state.staff) do
        if staff.job == job then table.insert(list, staff) end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

function Support.StudioCap(sim, Schema)
    return Schema.GetStudioCapacity(sim.state)
end

function Support.CountProducing(sim)
    local n = 0
    for _, song in pairs(sim.state.songs) do
        if song.state == "producing" then n = n + 1 end
    end
    return n
end

function Support.ProducingList(sim)
    local list = {}
    for _, song in pairs(sim.state.songs) do
        if song.state == "producing" then table.insert(list, song) end
    end
    table.sort(list, function(a, b) return (a.produceEndsAt or 0) < (b.produceEndsAt or 0) end)
    return list
end

function Support.StaffList(sim)
    local list = {}
    for _, staff in pairs(sim.state.staff) do table.insert(list, staff) end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

function Support.AttrGrade(value, Schema)
    return Schema.StatGrade(value)
end

function Support.StaffStatusLabel(staff, now, Schema)
    local status = Schema.StaffStatus(staff, now)
    if status == "producing" then return "制作中" end
    if status == "training" then return "培训中" end
    return "空闲"
end

return Support
