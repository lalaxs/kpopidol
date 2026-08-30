-- 探针：成员改名（RenameIdol）+ 看广告/广告券获取改名次数
-- 覆盖：改名成功扣次数、次数不足拒绝、同名拒绝、重名拒绝、空名拒绝；
--       WatchAdGainRenameCharge +1 次、UseAdTicket(kind=rename) 直通 +1 次；
--       GetInfo 返回 renameCharges、appearance.name 同步更新。
-- 服务方法返回多值 (ok, message, result)。
local debugLib = type(debug) == "table" and debug or {
    traceback = function(e) return tostring(e) end,
}

local passCount, failCount = 0, 0
local function Run(name, fn)
    local ok, err = xpcall(fn, function(e) return debugLib.traceback(e, 2) end)
    if ok then
        passCount = passCount + 1
        print("[PASS] " .. name)
    else
        failCount = failCount + 1
        print("[FAIL] " .. name .. "\n" .. tostring(err))
    end
end

_G.serverCloud = { scores = {}, iscores = {}, lists = {} }
_G.network = nil

local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
local Schema = require("IdolCompany.Data.Schema")

local TEST_UID = 27101
local profile = {
    profileId = "probe-idol-rename-1",
    manager = { name = "探针", appearance = { gender = "female" } },
    company = { name = "探针娱乐" },
}

local function NewSim()
    local sim = SimulationFacade.New()
    sim:SetOwnerId(TEST_UID)
    sim:SetPlayerProfile(profile)
    sim:BootstrapNewGame({})
    -- 开局没有在册练习生，造 2 名供改名测试
    for _ = 1, 2 do
        local idol = Schema.CreateIdol({ roomId = "office" })
        sim.state.idols[idol.id] = idol
    end
    return sim
end

local function FirstIdol(sim)
    for _, idol in pairs(sim.state.idols) do
        if type(idol) == "table" and idol.id then return idol end
    end
    error("应至少有一名练习生")
end

local function SecondIdol(sim, exceptId)
    for _, idol in pairs(sim.state.idols) do
        if type(idol) == "table" and idol.id and idol.id ~= exceptId then return idol end
    end
    error("应有两名练习生")
end

Run("GetInfo 默认 renameCharges=0", function()
    local sim = NewSim()
    local info = sim:GetAdRewardInfo()
    assert(info and info.renameCharges == 0,
        "初始改名次数应为 0，实际 " .. tostring(info and info.renameCharges))
end)

Run("次数不足改名被拒", function()
    local sim = NewSim()
    local idol = FirstIdol(sim)
    local ok, msg = sim:RenameIdol({ idolId = idol.id, name = "新名字" })
    assert(not ok, "0 次时改名应失败")
    assert(tostring(msg):find("次数不足", 1, true), "应提示次数不足，实际: " .. tostring(msg))
    assert(idol.name ~= "新名字", "名字不应被修改")
end)

Run("看广告获得改名次数(+1)后改名成功并扣次数", function()
    local sim = NewSim()
    local idol = FirstIdol(sim)
    local ok, msg = sim:WatchAdGainRenameCharge()
    assert(ok, "看广告获取次数应成功: " .. tostring(msg))
    assert(sim:GetAdRewardInfo().renameCharges == 1, "次数应为 1")

    local ok2, msg2 = sim:RenameIdol({ idolId = idol.id, name = "星野" })
    assert(ok2, "改名应成功: " .. tostring(msg2))
    assert(idol.name == "星野", "idol.name 应更新")
    assert(sim:GetAdRewardInfo().renameCharges == 0, "改名后次数应扣回 0")
end)

Run("改名同步 appearance.name", function()
    local sim = NewSim()
    local idol = FirstIdol(sim)
    idol.appearance = idol.appearance or {}
    idol.appearance.name = idol.name
    sim:WatchAdGainRenameCharge()
    local ok = sim:RenameIdol({ idolId = idol.id, name = "映雪" })
    assert(ok, "改名应成功")
    assert(idol.appearance.name == "映雪", "appearance.name 应同步更新")
end)

Run("新名与当前名相同被拒", function()
    local sim = NewSim()
    local idol = FirstIdol(sim)
    sim:WatchAdGainRenameCharge()
    local ok, msg = sim:RenameIdol({ idolId = idol.id, name = idol.name })
    assert(not ok, "同名改名应失败")
    assert(sim:GetAdRewardInfo().renameCharges == 1, "失败不应扣次数")
end)

Run("与其他成员重名被拒", function()
    local sim = NewSim()
    local idol = FirstIdol(sim)
    local other = SecondIdol(sim, idol.id)
    sim:WatchAdGainRenameCharge()
    local ok, msg = sim:RenameIdol({ idolId = idol.id, name = other.name })
    assert(not ok, "重名改名应失败: " .. tostring(msg))
    assert(tostring(msg):find("同名成员", 1, true), "应提示已有同名成员，实际: " .. tostring(msg))
    assert(sim:GetAdRewardInfo().renameCharges == 1, "失败不应扣次数")
end)

Run("空名/纯空白被拒", function()
    local sim = NewSim()
    local idol = FirstIdol(sim)
    sim:WatchAdGainRenameCharge()
    local ok = sim:RenameIdol({ idolId = idol.id, name = "" })
    assert(not ok, "空名应失败")
    local ok2 = sim:RenameIdol({ idolId = idol.id, name = "   " })
    assert(not ok2, "纯空白名应失败")
    assert(sim:GetAdRewardInfo().renameCharges == 1, "失败不应扣次数")
end)

Run("成员不存在被拒", function()
    local sim = NewSim()
    sim:WatchAdGainRenameCharge()
    local ok, msg = sim:RenameIdol({ idolId = "idol_not_exist", name = "任何人" })
    assert(not ok, "不存在成员应失败")
    assert(tostring(msg):find("成员不存在", 1, true), "应提示成员不存在，实际: " .. tostring(msg))
end)

Run("超长名拒绝（25 字 > 24 字符上限）", function()
    local sim = NewSim()
    local idol = FirstIdol(sim)
    sim:WatchAdGainRenameCharge()
    local tooLong = "一二三四五六七八九十一二三四五六七八九十一二三四五" -- 25 字
    local ok, msg = sim:RenameIdol({ idolId = idol.id, name = tooLong })
    assert(not ok, "25 字名应失败")
    assert(tostring(msg):find("24", 1, true), "应提示 24 字符上限，实际: " .. tostring(msg))
    assert(sim:GetAdRewardInfo().renameCharges == 1, "失败不应扣次数")
end)

Run("24 字边界名允许（本地模式与协议同限）", function()
    local sim = NewSim()
    local idol = FirstIdol(sim)
    sim:WatchAdGainRenameCharge()
    local exact = "一二三四五六七八九十一二三四五六七八九十一二三四" -- 24 字
    local ok, msg = sim:RenameIdol({ idolId = idol.id, name = exact })
    assert(ok, "24 字名应成功: " .. tostring(msg))
    assert(idol.name == exact, "名字应为 24 字新名")
end)

Run("退圈成员改名被拒", function()
    local sim = NewSim()
    local idol = FirstIdol(sim)
    idol.status = "retired"
    sim:WatchAdGainRenameCharge()
    local ok, msg = sim:RenameIdol({ idolId = idol.id, name = "退圈新名" })
    assert(not ok, "退圈成员应拒绝改名")
    assert(tostring(msg):find("退圈", 1, true), "应提示已退圈，实际: " .. tostring(msg))
    assert(sim:GetAdRewardInfo().renameCharges == 1, "失败不应扣次数")
end)

Run("广告券直通 rename：消耗 1 张券 +1 次改名机会", function()
    local sim = NewSim()
    sim.state.adBonus.adTickets = 2
    local ok, msg = sim:UseAdTicket({ kind = "rename" })
    assert(ok, "广告券直通改名次数应成功: " .. tostring(msg))
    assert(sim:GetAdRewardInfo().renameCharges == 1, "改名次数应为 1")
    assert(sim.state.adBonus.adTickets == 1, "广告券应剩 1 张")

    -- 券直通获得的次数可用于改名
    local idol = FirstIdol(sim)
    local ok2 = sim:RenameIdol({ idolId = idol.id, name = "知夏" })
    assert(ok2, "券获得的次数应可用于改名")
    assert(idol.name == "知夏", "名字应更新")
end)

Run("改名后 PushNotice 记录（notice 流）", function()
    local sim = NewSim()
    local idol = FirstIdol(sim)
    sim:WatchAdGainRenameCharge()
    sim:RenameIdol({ idolId = idol.id, name = "星妍" })
    local notices = sim.state.notices or {}
    assert(#notices >= 2, "应至少有 2 条公告，实际 " .. tostring(#notices))
    -- PushNotice 头插：最新公告在 notices[1]
    local latest = notices[1].text or ""
    assert(latest:find("星妍", 1, true), "最新公告应包含新名字，实际: " .. latest)
    assert(latest:find("剩余 0 次", 1, true), "公告应包含剩余次数，实际: " .. latest)
end)

print(string.format("[SUMMARY] idol_rename_probe pass=%d fail=%d", passCount, failCount))
if failCount > 0 then error("存在失败用例") end
