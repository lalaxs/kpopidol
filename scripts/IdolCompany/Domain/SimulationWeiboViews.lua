-- 拆分自 Domain/SimulationFacade.lua：微博/榜单查询组（Install 模式，挂载回门面表）
local Catalogs = require("IdolCompany.Data.Catalogs")
local Shared = require("IdolCompany.Domain.Shared")
local RankingService = require("IdolCompany.Domain.RankingService")
local WeiboService = require("IdolCompany.Domain.WeiboService")

local SimulationWeiboViews = {}

--- 把微博/榜单查询挂载到门面表（由 SimulationFacade 在文件末尾调用）
function SimulationWeiboViews.Install(Facade)
    local SimulationFacade = Facade

function SimulationFacade:GetWeiboHot()
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    return WeiboService.GetHotSearch(self)
end

--- 模拟微博社区：公司微博流（新的在前）
function SimulationFacade:GetWeiboPosts()
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    return WeiboService.GetPosts(self)
end

--- 模拟微博社区：按发行计划定位微博
function SimulationFacade:GetWeiboPostByRelease(releaseId)
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    return WeiboService.FindPostByRelease(self, releaseId)
end

--- 模拟微博社区：热搜话题讨论（无关联微博的热搜点击后展示）
function SimulationFacade:EnsureWeiboTopicThread(item)
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    return WeiboService.EnsureTopicThread(self, item)
end

--- 模拟微博社区：微博评论区补足到至少 minCount 条（打开弹窗时调用）
function SimulationFacade:EnsureWeiboPostComments(post, minCount)
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    return WeiboService.EnsurePostComments(self, post, minCount)
end

--- 模拟微博社区：查询某偶像当前在榜的个人趋势（心情变化来源，供档案弹窗 tips）
function SimulationFacade:GetIdolTrends(idolId)
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    return WeiboService.GetIdolTrends(self, idolId)
end

--- 挂载热搜运营执行器：多人服务端用它把加热/压热搜以运营事件写入全局榜；
--- 未挂载时（单机）运营直接落在本地榜。
function SimulationFacade:SetHotBoardOperator(operator)
    self._hotBoardOperator = operator
end

--- 热搜运营花费/效果计划（只读）：UI 展示加热/压热搜的效果与资金消耗
function SimulationFacade:GetTrendOpPlan(heat, action)
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    return WeiboService.TrendOpPlan(heat, action)
end

--- 热搜运营：花钱加热某条热搜（榜单内所有热搜均可，含其他玩家的趋势）
function SimulationFacade:BoostHotTopic(payload)
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    return WeiboService.OperateHotTopic(self, payload and payload.entryId, "boost")
end

--- 热搜运营：花钱压热搜（压低某条热搜的热度）
function SimulationFacade:SuppressHotTopic(payload)
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    return WeiboService.OperateHotTopic(self, payload and payload.entryId, "suppress")
end

--- 挂载事件热搜提交器：多人服务端用它把事件热搜提交到全局共享榜；
--- 未挂载时（单机）事件热搜落到本地榜。
function SimulationFacade:SetHotSubmitter(submitFn)
    self._hotSubmitter = submitFn
end

function SimulationFacade:GetHotSubmitter()
    return self._hotSubmitter
end


function SimulationFacade:_EnsureRankingNpcs()
    return RankingService.EnsureRankingNpcs(self)
end


--- 多团争用压力：房间占用 / 发行窗 / 日薪
function SimulationFacade:GetContentionStatus()
    return RankingService.GetContentionStatus(self)
end


function SimulationFacade:GetCatalogs()
    return Catalogs
end

-- ========== Tick ==========


end
return SimulationWeiboViews
