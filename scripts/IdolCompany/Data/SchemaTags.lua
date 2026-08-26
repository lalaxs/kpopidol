-- 拆分自 Data/Schema.lua：词条库存数据域（经 Schema 聚合导出）
local Schema = {}

local Catalogs = require("IdolCompany.Data.Catalogs")

function Schema.EmptyTagInventory()
    return {
        genre = {},
        theme = {},
        texture = {},
        mood = {},
    }
end

--- 向库存追加一条可消耗词条（曲风/主题/质感）
function Schema.AddConsumableTag(inventory, axis, tagDef)
    inventory = inventory or Schema.EmptyTagInventory()
    local bucket = inventory[axis]
    if type(bucket) ~= "table" then
        inventory[axis] = {}
        bucket = inventory[axis]
    end
    for _, item in ipairs(bucket) do
        if item.id == tagDef.id then
            item.count = (item.count or 0) + 1
            return item
        end
    end
    local entry = {
        id = tagDef.id,
        name = tagDef.name,
        rarity = tagDef.rarity or "normal",
        styleBias = tagDef.styleBias,
        count = 1,
    }
    table.insert(bucket, entry)
    return entry
end

--- 情绪词条：解锁即可反复选用，无品质档、无等级。
function Schema.EnsureMoodTag(inventory, moodDef)
    inventory = inventory or Schema.EmptyTagInventory()
    inventory.mood = inventory.mood or {}
    for _, item in ipairs(inventory.mood) do
        if item.id == moodDef.id then
            item.name = moodDef.name or item.name
            item.styleBias = moodDef.styleBias or item.styleBias
            item.unlocked = true
            item.level = nil
            item.exp = nil
            item.rarity = nil
            item.count = nil
            return item
        end
    end
    local entry = {
        id = moodDef.id,
        name = moodDef.name,
        styleBias = moodDef.styleBias,
        unlocked = true,
    }
    table.insert(inventory.mood, entry)
    return entry
end

-- 情绪词条无次数限制，解锁即永久可用；旧 id 兼容映射（改名后老存档自动迁移）
local MOOD_LEGACY_IDS = {
    ecstasy = "heartbeat",
}

function Schema.NormalizeTagInventory(inventory)
    local out = Schema.EmptyTagInventory()
    if type(inventory) ~= "table" then return out end
    for _, axis in ipairs({ "genre", "theme", "texture", "mood" }) do
        for _, item in ipairs(inventory[axis] or {}) do
            local itemId = item and item.id
            if axis == "mood" and itemId and MOOD_LEGACY_IDS[itemId] then
                itemId = MOOD_LEGACY_IDS[itemId]
            end
            local def = Catalogs.FindTagDef(axis, itemId)
            if def then
                if axis == "mood" then
                    Schema.EnsureMoodTag(out, def)
                else
                    local entry = Schema.AddConsumableTag(out, axis, def)
                    entry.count = math.max(0, tonumber(item.count) or entry.count or 0)
                end
            end
        end
    end
    -- 免费情绪（unlockFee=0）永远可用，异常档也自动补齐
    for _, def in ipairs(Catalogs.MOOD_TAGS) do
        if (def.unlockFee or 0) <= 0 and not Schema.FindTag(out, "mood", def.id) then
            Schema.EnsureMoodTag(out, def)
        end
    end
    return out
end


function Schema.ConsumeTag(inventory, axis, tagId)
    local bucket = inventory and inventory[axis]
    if type(bucket) ~= "table" then return false end
    for _, item in ipairs(bucket) do
        if item.id == tagId and (item.count or 0) > 0 then
            item.count = item.count - 1
            return true
        end
    end
    return false
end

function Schema.FindTag(inventory, axis, tagId)
    local bucket = inventory and inventory[axis]
    if type(bucket) ~= "table" then return nil end
    for _, item in ipairs(bucket) do
        if item.id == tagId then return item end
    end
    return nil
end

return Schema
