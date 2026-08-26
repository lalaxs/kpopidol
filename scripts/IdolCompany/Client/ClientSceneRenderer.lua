local ClientSceneRenderer = {}
ClientSceneRenderer.__index = ClientSceneRenderer

function ClientSceneRenderer.New(deps)
    local self = setmetatable({}, ClientSceneRenderer)
    self.deps = deps or {}
    return self
end

function ClientSceneRenderer:Draw(nvgContext, fontId, width, height, elapsed)
    local deps = self.deps
    if deps.IsSessionReplaced() then
        nvgBeginPath(nvgContext)
        nvgRect(nvgContext, 0, 0, width, height)
        nvgFillColor(nvgContext, nvgRGBA(0, 0, 0, 255))
        nvgFill(nvgContext)
        return
    end

    local onboarding = deps.GetOnboarding()
    if onboarding and onboarding:IsBlocking() and onboarding.state == "appearance" then
        deps.GetCharacterEditor():Draw(nvgContext, fontId, width, height, elapsed, true)
        return
    end
    if onboarding and onboarding:IsBlocking() then
        return
    end

    local activePage = deps.GetActivePage()
    if activePage == "character" then
        -- 编辑成员外形时使用与开局捏脸界面一致的预览风格（粉白底 + 预览区占 41%），
        -- 且不重复显示形象上方名字（顶部标题已展示成员名）
        local isIdolAppearanceEdit = deps.GetIsIdolAppearanceEdit and deps.GetIsIdolAppearanceEdit() or false
        deps.GetCharacterEditor():Draw(nvgContext, fontId, width, height, elapsed, isIdolAppearanceEdit, not isIdolAppearanceEdit)
        return
    end

    if activePage == "rooms" or activePage == "lobby" then
        local roomRenderer = deps.GetRoomRenderer()
        roomRenderer.ROOM_VIEWPORT = deps.GetRoomViewport()
        local activeRoom = deps.GetActiveRoom()
        if activeRoom == "practice" then activeRoom = deps.EnsureSelectedPracticeRoom() end
        if activeRoom == "lounge" then activeRoom = deps.EnsureSelectedLoungeRoom() end
        roomRenderer.Draw(nvgContext, fontId, width, height, deps.GetSimulation(), activeRoom, elapsed,
            true, deps.GetPracticeSimulation(), deps.GetOfficeSimulation(), not deps.IsDecorActive())
        if deps.IsDecorActive() then
            local decorMode = deps.GetDecorMode()
            decorMode.ClampScroll(width)
            decorMode.Draw(nvgContext, fontId, width, height)
        end
        return
    end

    local colors = deps.GetColors()
    nvgBeginPath(nvgContext)
    nvgRect(nvgContext, 0, 0, width, height)
    nvgFillColor(nvgContext, nvgRGBA(colors.canvas[1], colors.canvas[2], colors.canvas[3], colors.canvas[4]))
    nvgFill(nvgContext)
end

return ClientSceneRenderer
