-- 拆分自 Domain/SimulationFacade.lua：调试命令组（Install 模式，挂载回门面表）
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Shared = require("IdolCompany.Domain.Shared")
local CompanyService = require("IdolCompany.Domain.CompanyService")
local PracticeService = require("IdolCompany.Domain.PracticeService")

local SimulationDebug = {}

--- 把调试命令挂载到门面表（避免循环 require，由 SimulationFacade 在文件末尾调用）
function SimulationDebug.Install(Facade)
    local SimulationFacade = Facade

function SimulationFacade:DebugEnsureGroup(payload)
    return CompanyService.DebugEnsureGroup(self, payload)
end


function SimulationFacade:DebugAddPrep(payload)
    return CompanyService.DebugAddPrep(self, payload)
end


function SimulationFacade:DebugSetCompanyLevel(payload)
    return CompanyService.DebugSetCompanyLevel(self, payload)
end


function SimulationFacade:DebugMaxEverything(payload)
    return CompanyService.DebugMaxEverything(self, payload)
end


function SimulationFacade:DebugFinishAlbum(payload)
    return CompanyService.DebugFinishAlbum(self, payload)
end


function SimulationFacade:DebugSkipTraining(payload)
    payload = payload or {}
    local count = PracticeService.SkipActiveSchedules(self)
    Shared.PushNotice(self.state, count > 0
        and ("调试：已完成 " .. count .. " 项练习/休息日程。")
        or "调试：没有进行中的练习/休息日程。")
    self:_SyncLegacyViews()
    return Shared.Ok("训练已跳过", { count = count })
end


function SimulationFacade:DebugAddCash(payload)
    return CompanyService.DebugAddCash(self, payload)
end


--- 调试：直接下发指定数量的装修礼包（一位奖励），供测试领取流程
function SimulationFacade:DebugAddDecorGift(payload)
    payload = payload or {}
    local count = math.max(1, math.min(99, math.floor(tonumber(payload.count) or 1)))
    local DecorService = require("IdolCompany.Domain.DecorService")
    self.state.decorGiftPacks = DecorService.GetDecorGiftPacks(self.state) + count
    Shared.PushNotice(self.state, string.format("调试：下发 %d 个装修礼包（当前 %d）", count, self.state.decorGiftPacks))
    self:_SyncLegacyViews()
    return Shared.Ok("已下发装修礼包", { count = count, packs = self.state.decorGiftPacks })
end


function SimulationFacade:DebugFinishMusicVideo(payload)
    return CompanyService.DebugFinishMusicVideo(self, payload)
end


function SimulationFacade:DebugFinishSongProduction(payload)
    return CompanyService.DebugFinishSongProduction(self, payload)
end


end
return SimulationDebug
