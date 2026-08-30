--[[
  Rng — 确定性伪随机（Park–Miller 线性同余，MINSTD）。
  用于需要跨端一致 / 可回放 / 可回归测试的随机管线：
    - 对手榜（ShowService.BuildStageBoard：同一场次反复查看不换对手）
    - 舞台/综艺随机事件（ShowEventService：种子落 live.rngState 可序列化，
      探针脚本、离线补事件与在线推进走同一条确定链路，跑分可回归）
  math.random 仍可用于纯本地一次性表现（如开局粉丝随机量），
  但禁止在进入存档/评分的管线里使用。
]]

local Rng = {}

Rng.MOD = 2147483647 -- 2^31 - 1（梅森素数模）
Rng.MULT = 16807     -- Lehmer / MINSTD 乘子

--- 字符串 → 稳定整数种子（djb2）：同一输入永远得到同一种子
function Rng.Seed(text)
    local str = tostring(text or "")
    local seed = 5381
    for i = 1, #str do
        seed = (seed * 33 + string.byte(str, i)) % Rng.MOD
    end
    return seed
end

--- 推进一步，返回新状态（整数）。0 / 负数按 Park–Miller 约束收束，避免锁死。
function Rng.Step(state)
    state = state % Rng.MOD
    if state <= 0 then state = state + Rng.MOD - 1 end
    return (state * Rng.MULT) % Rng.MOD
end

--- 状态 → [0, 1) 随机数
function Rng.Value(state)
    return (state % Rng.MOD) / Rng.MOD
end

--- 闭包生成器：适合无需落盘的调用点（对手榜等一次性生成场景）
function Rng.Generator(seed)
    local state = seed
    return function()
        state = Rng.Step(state)
        return Rng.Value(state)
    end
end

return Rng
