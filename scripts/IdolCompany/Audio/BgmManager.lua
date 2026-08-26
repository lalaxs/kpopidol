-- IdolCompany/Audio/BgmManager.lua
-- 背景音乐管理：进入游戏后按随机顺序循环播放全部 BGM。
-- 使用常驻独立节点承载 SoundSource（不依赖 3D 场景），因此切换场景/页面不会中断播放。
-- 音源类型为 SOUND_MASTER，跟随设置弹窗中的「音乐音量」滑条。
--
-- 播放策略：每次进入游戏将全部曲目 Fisher-Yates 洗牌，按该顺序依次播放；
-- 播完一轮后重新洗牌再循环。切换场景不切歌。

local BgmManager = {}

---@type Node|nil
local hostNode_ = nil
---@type SoundSource|nil
local source_ = nil
---@type LuaScriptObject|nil
local scriptObject_ = nil
---@type table<integer, Sound> 已成功加载的 BGM 资源（1 起索引）
local sounds_ = {}
---@type integer[] 当前随机播放顺序（sounds_ 的索引）
local order_ = {}
---@type integer 当前顺序中的位置（从 1 开始）
local currentIndex_ = 1
---@type boolean
local lastPlaying_ = false
---@type boolean
local initialized_ = false

-- BGM 资源路径（相对 assets/ 资源根目录）
local BGM_PATHS = {
    "audio/bgm_main_menu.ogg",        -- 星梦启航（主界面明亮偶像流行）
    "audio/bgm_lounge.ogg",           -- 午后休息室（治愈轻流行）
    "audio/bgm_main_menu_quiet.ogg",  -- 星梦轻语（主界面风格 · 安静版）
    "audio/bgm_lounge_quiet.ogg",     -- 静夜暖茶（休息室风格 · 深夜版）
    "audio/bgm_night_practice.ogg",   -- 月光练习（偶像流行 × 治愈融合 · 夜晚）
}

--- Fisher-Yates 洗牌（原地）
---@param list integer[]
local function Shuffle(list)
    for i = #list, 2, -1 do
        local j = math.random(1, i)
        list[i], list[j] = list[j], list[i]
    end
end

--- 播放当前顺序的下一首；一轮结束后重新洗牌再循环
local function PlayNext()
    if #order_ == 0 or not source_ then return end
    if currentIndex_ > #order_ then
        Shuffle(order_)
        currentIndex_ = 1
    end
    local index = order_[currentIndex_]
    ---@type Sound|nil
    local sound = nil
    sound = sounds_[index]
    if not sound then return end
    source_:Play(sound)
    print("[BGM] 正在播放 #" .. index .. " " .. BGM_PATHS[index])
    currentIndex_ = currentIndex_ + 1
end

--- 每帧检查当前歌曲是否播放结束（下降沿检测，幂等）
local function HandleFrame()
    if not initialized_ or not source_ then return end
    local playing = source_:IsPlaying()
    if playing ~= lastPlaying_ then
        lastPlaying_ = playing
        if not playing then
            PlayNext()
        end
    end
end

--- 初始化：加载全部 BGM 资源、创建常驻宿主节点并开始随机顺序播放。
--- 必须在 Start 流程中（cache/audio 可用后）调用一次。
function BgmManager.Init()
    if initialized_ then return end

    hostNode_ = Node()
    hostNode_.name = "BgmHost"
    source_ = hostNode_:CreateComponent("SoundSource")
    source_.soundType = SOUND_MASTER
    source_.gain = 1.0

    for i, path in ipairs(BGM_PATHS) do
        local sound = cache:GetResource("Sound", path)
        if not sound then
            print("[BGM] 警告：无法加载 " .. path)
        else
            sound.looped = false
            table.insert(sounds_, sound)
        end
    end
    if #sounds_ == 0 then
        print("[BGM] 无可用音乐，跳过初始化。")
        hostNode_:Dispose()
        hostNode_ = nil
        source_ = nil
        return
    end

    -- 初始化随机播放顺序（每次进入游戏重新洗牌）
    order_ = {}
    for i = 1, #sounds_ do order_[i] = i end
    Shuffle(order_)
    currentIndex_ = 1

    -- 用 BeginFrame 驱动轮询（该事件每帧可靠触发，不会因场景/页面切换而丢失）
    scriptObject_ = hostNode_:CreateScriptObject("LuaScriptObject")
    if scriptObject_ then
        scriptObject_:SubscribeToEvent("BeginFrame", function()
            HandleFrame()
        end)
    else
        print("[BGM] 警告：无法创建脚本对象，将只播放首曲。")
    end

    initialized_ = true
    PlayNext()
    print(string.format("[BGM] 背景音乐已就绪，共 %d 首，随机顺序循环播放。", #sounds_))
end

--- 停止并清理：取消事件订阅、释放节点。
function BgmManager.Stop()
    if not initialized_ then return end
    if scriptObject_ then
        scriptObject_:UnsubscribeFromAllEvents()
        scriptObject_ = nil
    end
    if source_ then
        source_:Stop()
        source_ = nil
    end
    if hostNode_ then
        hostNode_:Dispose()
        hostNode_ = nil
    end
    sounds_ = {}
    order_ = {}
    currentIndex_ = 1
    lastPlaying_ = false
    initialized_ = false
    print("[BGM] 背景音乐已停止。")
end

return BgmManager
