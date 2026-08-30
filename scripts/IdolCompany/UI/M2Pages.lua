--[[
  原型对标 UI 聚合入口（兼容 require "IdolCompany.UI.M2Pages"）
  页面实现已拆到 UI/*Page.lua / RoomsPanel.lua
]]

local Shared = require("IdolCompany.UI.Shared")

---@type table<string, function>
local M2Pages = {}

-- 状态 API
M2Pages.GetUI = Shared.GetUI
M2Pages.ResetCreateWizard = Shared.ResetCreateWizard
M2Pages.ResetAlbumWizard = Shared.ResetAlbumWizard
M2Pages.ResetReleaseWizard = Shared.ResetReleaseWizard
M2Pages.ResetAssignWizard = Shared.ResetAssignWizard
M2Pages.ResetBookShowWizard = Shared.ResetBookShowWizard

-- 注册各页
require("IdolCompany.UI.GroupsPage")(M2Pages)
require("IdolCompany.UI.TrophyRoom")(M2Pages)
require("IdolCompany.UI.GroupWizards")(M2Pages)
require("IdolCompany.UI.ProducePage")(M2Pages)
require("IdolCompany.UI.RecruitPage")(M2Pages)
require("IdolCompany.UI.RankPage")(M2Pages)
require("IdolCompany.UI.ShowEventPage")(M2Pages)
require("IdolCompany.UI.ReportPage")(M2Pages)
require("IdolCompany.UI.RoomsPanel")(M2Pages)
require("IdolCompany.UI.CompanyPanel")(M2Pages)
require("IdolCompany.UI.RankingBoard")(M2Pages)
require("IdolCompany.UI.MusicChartBoard")(M2Pages)
require("IdolCompany.UI.CompanyOverview")(M2Pages)
require("IdolCompany.UI.WeiboPage")(M2Pages)
require("IdolCompany.UI.SpeedUpModal")(M2Pages)
require("IdolCompany.UI.ShowScheduleModal")(M2Pages)
require("IdolCompany.UI.WelfareModal")(M2Pages)
require("IdolCompany.UI.RewardMailModal")(M2Pages)

return M2Pages
