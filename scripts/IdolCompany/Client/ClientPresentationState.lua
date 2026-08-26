local ClientPresentationState = {}
ClientPresentationState.__index = ClientPresentationState

function ClientPresentationState.New()
    local self = setmetatable({}, ClientPresentationState)
    self.activePage = "rooms"
    self.activeRoom = "office"
    self.signatures = {
        recruit = nil,
        groups = nil,
        hud = nil,
        rooms = nil,
        rank = nil,
        produce = nil,
        report = nil,
        weibo = nil,
    }
    return self
end

function ClientPresentationState:ResetNavigation(page, room)
    self.activePage = page or "rooms"
    self.activeRoom = room or "office"
end

function ClientPresentationState:GetPageSignature(name)
    return self.signatures[name]
end

function ClientPresentationState:SetPageSignature(name, value)
    self.signatures[name] = value
end

return ClientPresentationState
