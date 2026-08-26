local PlayerProfile = require("IdolCompany.Persistence.PlayerProfile")
local CharacterEditor = require("IdolCompany.CharacterEditor")

local Onboarding = {}
Onboarding.__index = Onboarding

local SAFE_STATES = {
    appearance = true,
    identity = true,
    company = true,
    review = true,
}

function Onboarding.New(characterEditor, callbacks)
    local self = setmetatable({}, Onboarding)
    self:Init(characterEditor, callbacks)
    return self
end

function Onboarding:Init(characterEditor, callbacks)
    self.characterEditor = characterEditor
    self.callbacks = callbacks or {}
    self.state = "boot"
    self.profile = nil
    self.draft = nil
    self.loadWarning = ""
    self.managerNameError = ""
    self.companyNameError = ""
    self.errorMessage = ""
    self.appearanceScrollPositions = {}
end

function Onboarding:NotifyChanged()
    if self.callbacks.onChanged then self.callbacks.onChanged(self) end
end

function Onboarding:Initialize()
    self.loadWarning = ""
    local profile, errorCode = PlayerProfile.Load()
    if profile then
        self.profile = profile
        self.characterEditor:ApplyPlayerAppearance(profile.manager.appearance)
        self.state = "complete"
        print("[ONBOARDING] 已加载完成的经纪人档案。")
        return
    end

    -- 创建过程不落盘。若上次中途离开留下旧草稿，直接清掉，下次从欢迎页重新开始。
    if PlayerProfile.LoadDraft() then
        PlayerProfile.DeleteDraft()
        print("[ONBOARDING] 已丢弃未完成的创建草稿，创建过程不存档。")
    end

    -- 区分「首次进入」与「已有档案异常」：损坏/不完整的本地档案不能静默丢弃，需要告知玩家
    if errorCode == "invalid_json" or errorCode == "invalid_profile" or errorCode == "incomplete" then
        self.loadWarning = "检测到本地档案异常，已为你重置，请重新创建档案。"
        print("[ONBOARDING] 已有档案异常（" .. tostring(errorCode) .. "），已重置档案。")
    elseif errorCode == "open_failed" then
        self.loadWarning = "档案读取暂时失败，请稍后重试进入游戏。"
        print("[ONBOARDING] 档案读取暂时失败，稍后重试。")
    end

    self.state = "welcome"
    print("[ONBOARDING] 首次进入，显示经纪人创建流程。")
end

function Onboarding:IsBlocking()
    return self.state ~= "complete"
end

function Onboarding:GetProfile()
    return self.profile
end

function Onboarding:GetDraft()
    return self.draft
end

function Onboarding:SetAppearanceScrollY(scrollY)
    local categoryId = self.characterEditor:GetCategory()
    self.appearanceScrollPositions[categoryId] = math.max(0, tonumber(scrollY) or 0)
end

function Onboarding:GetAppearanceScrollY()
    local categoryId = self.characterEditor:GetCategory()
    return self.appearanceScrollPositions[categoryId] or 0
end

function Onboarding:StartNew()
    local appearance = self.characterEditor:GetCurrentCopy()
    appearance.name = ""
    self.appearanceScrollPositions = {}
    self.loadWarning = ""
    self.draft = PlayerProfile.CreateDraft(appearance)
    self.characterEditor:SetCurrent(self.draft.appearance)
    self.state = "appearance"
    print("[ONBOARDING] 已开始创建经纪人资料（仅内存，确认开业后才存档）。")
    self:NotifyChanged()
end

function Onboarding:DiscardAndRestart()
    self.draft = nil
    self.loadWarning = ""
    self.state = "welcome"
    print("[ONBOARDING] 已返回欢迎页，创建进度未保存。")
    self:NotifyChanged()
end

function Onboarding:Tick(_timeStep)
end

function Onboarding:GoTo(state)
    if not self.draft then return end
    if not SAFE_STATES[state] then return end
    self.state = state
    self.draft.state = state
    print("[ONBOARDING] 进入步骤：" .. state)
    self:NotifyChanged()
end

function Onboarding:SetGender(gender)
    self.characterEditor:SetGender(gender)
    self:NotifyChanged()
end

function Onboarding:SetCategory(categoryId)
    self.characterEditor:SetCategory(categoryId)
    self:NotifyChanged()
end

function Onboarding:SetOption(optionId)
    self.characterEditor:SetOption(optionId)
    self:NotifyChanged()
end

function Onboarding:SetColor(color)
    self.characterEditor:SetColor(color)
    self:NotifyChanged()
end

function Onboarding:RandomizeAppearance()
    local name = self.draft and self.draft.managerName or ""
    local currentGender = self.characterEditor:GetCurrent().gender
    self.characterEditor:SetCurrent(CharacterEditor.CreateRandomAppearance(name, currentGender))
    self:NotifyChanged()
end

function Onboarding:ResetAppearance()
    local name = self.draft and self.draft.managerName or ""
    self.characterEditor:SetCurrent(CharacterEditor.CreateDefaultAppearance(name))
    self:NotifyChanged()
end

function Onboarding:SetManagerName(value)
    if not self.draft then return end
    self.draft.managerName = tostring(value or "")
    local _, message = PlayerProfile.ValidateManagerName(self.draft.managerName)
    self.managerNameError = message
end

function Onboarding:RandomizeManagerName()
    local name = PlayerProfile.GenerateManagerName()
    self:SetManagerName(name)
    self.managerNameError = ""
    return name
end

function Onboarding:ConfirmManagerName(value)
    self:SetManagerName(value)
    local valid, message, normalized = PlayerProfile.ValidateManagerName(self.draft.managerName)
    self.managerNameError = message
    if not valid then self:NotifyChanged() return false end
    self.draft.managerName = normalized
    self.characterEditor:SetCurrentName(normalized)
    self:GoTo("company")
    return true
end

function Onboarding:SetCompanyName(value)
    if not self.draft then return end
    self.draft.companyName = tostring(value or "")
    local _, message = PlayerProfile.ValidateCompanyName(self.draft.companyName)
    self.companyNameError = message
end

function Onboarding:RandomizeCompanyName()
    local name = PlayerProfile.GenerateCompanyName()
    self:SetCompanyName(name)
    self.companyNameError = ""
    return name
end

function Onboarding:ConfirmCompanyName(value)
    self:SetCompanyName(value)
    local valid, message, normalized = PlayerProfile.ValidateCompanyName(self.draft.companyName)
    self.companyNameError = message
    if not valid then self:NotifyChanged() return false end
    self.draft.companyName = normalized
    self:GoTo("review")
    return true
end

function Onboarding:Commit()
    if not self.draft then return false end
    local nameValid, nameMessage, managerName = PlayerProfile.ValidateManagerName(self.draft.managerName)
    local companyValid, companyMessage, companyName = PlayerProfile.ValidateCompanyName(self.draft.companyName)
    if not nameValid or not companyValid then
        self.errorMessage = nameMessage ~= "" and nameMessage or companyMessage
        self.state = "error"
        self:NotifyChanged()
        return false
    end

    self.state = "committing"
    self.characterEditor:SetCurrentName(managerName)
    local appearance = CharacterEditor.NormalizeAppearance(self.characterEditor:GetCurrentCopy())
    appearance.name = managerName
    local profile = {
        version = 2,
        onboardingCompleted = true,
        profileId = PlayerProfile.GenerateProfileId(),
        manager = { name = managerName, appearance = appearance },
        company = { name = companyName },
    }

    if not PlayerProfile.Save(profile) then
        self.errorMessage = "无法保存玩家资料，请重试后再进入游戏。"
        self.state = "error"
        self:NotifyChanged()
        return false
    end

    self.characterEditor:SetCurrent(appearance)
    if not self.characterEditor:SavePlayerAppearance() then
        print("[ONBOARDING] 警告：正式资料已保存，但角色编辑器兼容存档同步失败。")
    end
    PlayerProfile.DeleteDraft()
    self.profile = profile
    self.draft = nil
    self.state = "complete"
    print("[ONBOARDING] 经纪人资料创建完成：" .. managerName .. " / " .. companyName)
    if self.callbacks.onCompleted then self.callbacks.onCompleted(profile) end
    return true
end

return Onboarding
