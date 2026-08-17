local LocalCompanyRepository = {}
LocalCompanyRepository.__index = LocalCompanyRepository

function LocalCompanyRepository.New(profileStore)
    local self = setmetatable({}, LocalCompanyRepository)
    self.profileStore = profileStore
    self.source = "local"
    return self
end

function LocalCompanyRepository:Load()
    return self.profileStore.LoadGameSave()
end

function LocalCompanyRepository:Save(simulation)
    return self.profileStore.SaveGameSave(simulation:ExportSaveData())
end

function LocalCompanyRepository:GetSource()
    return self.source
end

return LocalCompanyRepository
