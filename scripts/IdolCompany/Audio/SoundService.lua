-- IdolCompany/Audio/SoundService.lua
-- 轻量音效服务：负责加载与播放游戏内的短音效。
--
-- 本游戏为纯 NanoVG 2D 界面（无 3D 场景），因此使用常驻独立节点承载 SoundSource，
-- 音源类型统一设为 SOUND_EFFECT，跟随设置弹窗中的「音效音量」滑条。
-- 每个音效在独立 SoundSource 上播放（互不打断），播完自动清理。

local SoundService = {}

---@type table<string, Sound|nil>
local sounds_ = {}
---@type Node|nil
local hostNode_ = nil
local initialized_ = false

-- 音效资源路径（相对 assets/ 资源根目录）
local SOUND_PATHS = {
    uiClick = "audio/sfx/ui_click.wav",
    idolBounce = "audio/sfx/idol_bounce.mp3",
}

--- 初始化：预加载音效资源并创建常驻音源宿主节点。
--- 必须在 Start 流程中（cache/audio 可用后）调用一次。
function SoundService.Init()
    if initialized_ then return end
    hostNode_ = Node()
    hostNode_.name = "SfxHost"
    for key, path in pairs(SOUND_PATHS) do
        sounds_[key] = cache:GetResource("Sound", path)
        if not sounds_[key] then
            print("[SOUND] 警告：无法加载音效 " .. path)
        end
    end
    initialized_ = true
    print("[SOUND] 音效服务已就绪。")
end

--- 内部：在独立 SoundSource 上播放短音效（互不打断、播完自动移除组件）
---@param sound Sound|nil
---@param gain number 音量倍率（0-1）
local function PlaySfx(sound, gain)
    if not initialized_ or not sound or not hostNode_ then return end
    local source = hostNode_:CreateComponent("SoundSource")
    source.soundType = SOUND_EFFECT
    if gain and gain ~= 1 then
        source.gain = gain
    end
    source.autoRemoveMode = REMOVE_COMPONENT
    source:Play(sound)
end

--- 播放 UI 按钮点击音效
function SoundService.PlayUiClick()
    PlaySfx(sounds_.uiClick, 0.5)
end

--- 播放偶像下落回弹音效
function SoundService.PlayIdolBounce()
    PlaySfx(sounds_.idolBounce, 0.45)
end

return SoundService
