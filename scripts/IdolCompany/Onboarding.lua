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
    self.managerNameError = ""
    self.companyNameError = ""
    self.errorMessage = ""
    self.savePending = false
    self.saveDelay = 0
    self.appearanceScrollPositions = {}
end

function Onboarding:NotifyChanged()
    if self.callbacks.onChanged then self.callbacks.onChanged(self) end
end

function Onboarding:Initialize()
    local profile = PlayerProfile.Load()
    if profile then
        self.profile = profile
        self.characterEditor:ApplyPlayerAppearance(profile.manager.appearance)
        self.state = "complete"
        print("[ONBOARDING] 已加载完成的经纪人档案。")
        return
    end

    local draft = PlayerProfile.LoadDraft()
    if draft then
        self.draft = draft
        if not SAFE_STATES[draft.state] then draft.state = "appearance" end
        self.characterEditor:SetCurrent(draft.appearance)
        self.state = "resume"
        print("[ONBOARDING] 检测到未完成的创建草稿。")
        return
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
    self.draft = PlayerProfile.CreateDraft(appearance)
    self.characterEditor:SetCurrent(self.draft.appearance)
    self.state = "appearance"
    PlayerProfile.SaveDraft(self.draft)
    print("[ONBOARDING] 已创建新的经纪人资料草稿。")
    self:NotifyChanged()
end

function Onboarding:Resume()
    if not self.draft then return end
    self.state = SAFE_STATES[self.draft.state] and self.draft.state or "appearance"
    self.characterEditor:SetCurrent(self.draft.appearance)
    self:NotifyChanged()
end

function Onboarding:DiscardAndRestart()
    PlayerProfile.DeleteDraft()
    self.draft = nil
    self.state = "welcome"
    print("[ONBOARDING] 已丢弃旧草稿。")
    self:NotifyChanged()
end

function Onboarding:SaveDraftNow()
    if not self.draft then return false end
    self.draft.state = self.state
    self.draft.appearance = self.characterEditor:GetCurrentCopy()
    local ok = PlayerProfile.SaveDraft(self.draft)
    self.savePending = false
    self.saveDelay = 0
    return ok
end

function Onboarding:ScheduleSave()
    self.savePending = true
    self.saveDelay = 0.4
end

function Onboarding:Tick(timeStep)
    if not self.savePending then return end
    self.saveDelay = self.saveDelay - timeStep
    if self.saveDelay <= 0 then self:SaveDraftNow() end
end

function Onboarding:GoTo(state)
    if not self.draft then return end
    self:SaveDraftNow()
    self.state = state
    self.draft.state = state
    PlayerProfile.SaveDraft(self.draft)
    print("[ONBOARDING] 进入步骤：" .. state)
    self:NotifyChanged()
end

function Onboarding:SetGender(gender)
    self.characterEditor:SetGender(gender)
    self:ScheduleSave()
    self:NotifyChanged()
end

function Onboarding:SetCategory(categoryId)
    self.characterEditor:SetCategory(categoryId)
    self:NotifyChanged()
end

function Onboarding:SetOption(optionId)
    self.characterEditor:SetOption(optionId)
    self:ScheduleSave()
    self:NotifyChanged()
end

function Onboarding:SetColor(color)
    self.characterEditor:SetColor(color)
    self:ScheduleSave()
    self:NotifyChanged()
end

function Onboarding:RandomizeAppearance()
    local name = self.draft and self.draft.managerName or ""
    local currentGender = self.characterEditor:GetCurrent().gender
    self.characterEditor:SetCurrent(CharacterEditor.CreateRandomAppearance(name, currentGender))
    self:ScheduleSave()
    self:NotifyChanged()
end

function Onboarding:ResetAppearance()
    local name = self.draft and self.draft.managerName or ""
    self.characterEditor:SetCurrent(CharacterEditor.CreateDefaultAppearance(name))
    self:ScheduleSave()
    self:NotifyChanged()
end

function Onboarding:SetManagerName(value)
    if not self.draft then return end
    self.draft.managerName = tostring(value or "")
    local _, message = PlayerProfile.ValidateManagerName(self.draft.managerName)
    self.managerNameError = message
    self:ScheduleSave()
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
    self:ScheduleSave()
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
        version = 1,
        onboardingCompleted = true,
        manager = { name = managerName, appearance = appearance },
        company = { name = companyName },
    }

    if not PlayerProfile.Save(profile) then
        self.errorMessage = "无法保存玩家资料，你的创建草稿仍然保留。"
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
