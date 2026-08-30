local Time = {}

Time.HOUR = 3600
Time.DAY = 86400
Time.OFFLINE_CAP = 8 * Time.HOUR

--- 业务时区偏移（秒）：自然日 / 星期 / 小时等日历口径统一按该偏移折算。
--- 目前为 UTC+8（Asia/Shanghai，无 DST）。海外发布时只需改这一处
--- （或改为读启动配置 / 平台区域设置），不要在业务代码里散落 +8。
Time.TZ_OFFSET = 8 * Time.HOUR

--- Lua 5.4 的 os.date 要求整数秒；服务端 Tick 会带入 float dt
function Time.AsUnix(unix)
    local n = tonumber(unix)
    if not n then return Time.Now() end
    -- floor 到整秒；负数也按时间戳语义收束
    if n >= 0 then
        return math.floor(n)
    end
    return -math.floor(-n)
end

--- 权威真实时间（Unix 秒）：
--- 客户端优先用引擎权威时间源 common.get_server_time()（服务端 NTP 时钟 + 单调推算，
--- 玩家修改设备时间/设备时钟漂移均不影响）；服务端没有该接口时回退 os.time()
--- （服务端进程时钟由部署平台 NTP 同步，本身就是权威时间）。
function Time.RealNow()
    local commonApi = rawget(_G, "common")
    if type(commonApi) == "table" and type(commonApi.get_server_time) == "function" then
        local ok, sec = pcall(commonApi.get_server_time)
        if ok and type(sec) == "number" and sec > 0 then
            return math.floor(sec)
        end
    end
    return os.time()
end

function Time.Now()
    return Time.RealNow()
end

--- Asia/Shanghai day key approximation: UTC+8 without DST.
function Time.DayKey(unix)
    local shifted = Time.AsUnix(unix) + Time.TZ_OFFSET
    return os.date("!%Y-%m-%d", shifted)
end

--- ISO 风格周键：YYYY-Www（基于 UTC+8 自然周，周一为一周开始）
function Time.WeekKey(unix)
    local shifted = Time.AsUnix(unix) + Time.TZ_OFFSET
    local dayStart = shifted - (shifted % Time.DAY)
    local wday = tonumber(os.date("!%w", dayStart)) -- 0=Sun
    -- 转到周一：Sun=0 → 回退 6 天；Mon=1 → 0；Tue=2 → 1 ...
    local mondayOffset = (wday == 0) and 6 or (wday - 1)
    local monday = dayStart - mondayOffset * Time.DAY
    return os.date("!%Y-W%W", monday)
end

function Time.Weekday(unix)
    local shifted = Time.AsUnix(unix) + Time.TZ_OFFSET
    return tonumber(os.date("!%w", shifted)) -- 0=Sunday
end

function Time.DayStart(unix)
    local shifted = Time.AsUnix(unix) + Time.TZ_OFFSET
    local dayStartUtc = shifted - (shifted % Time.DAY)
    return dayStartUtc - Time.TZ_OFFSET
end

--- 本周一 00:00（UTC+8），周一为一周开始
function Time.MondayStart(unix)
    local dayStart = Time.DayStart(unix)
    local wday = Time.Weekday(dayStart)
    local mondayOffset = (wday == 0) and 6 or (wday - 1)
    return dayStart - mondayOffset * Time.DAY
end

--- UTC+8 当天小时 0～23（可带小数）
function Time.HourOfDay(unix)
    local shifted = Time.AsUnix(unix) + Time.TZ_OFFSET
    return (shifted % Time.DAY) / Time.HOUR
end

function Time.AtHour(dayStart, hour)
    return Time.DayStart(dayStart) + (tonumber(hour) or 0) * Time.HOUR
end

function Time.FormatMd(unix)
    local shifted = Time.AsUnix(unix) + Time.TZ_OFFSET
    return os.date("!%m/%d", shifted)
end

function Time.FormatClock(unix)
    local shifted = Time.AsUnix(unix) + Time.TZ_OFFSET
    return os.date("!%m-%d %H:%M", shifted)
end

--- 顶栏时钟：只显示时分，不带日期
function Time.FormatHm(unix)
    local shifted = Time.AsUnix(unix) + Time.TZ_OFFSET
    return os.date("!%H:%M", shifted)
end

--- 时长文本：不足 1 小时只显示分钟；1 小时以上显示「X小时」或「X小时Y分」。
function Time.FormatDuration(seconds)
    -- 四舍五入到秒，避免 1/6*3600=599.99… 这类浮点误差把「10分」显示成「9分」
    seconds = math.max(0, math.floor((tonumber(seconds) or 0) + 0.5))
    local h = math.floor(seconds / 3600)
    local m = math.floor((seconds % 3600) / 60)
    if h > 0 and m > 0 then
        return string.format("%d小时%d分", h, m)
    end
    if h > 0 then
        return string.format("%d小时", h)
    end
    return string.format("%d分", m)
end

--- 小时数 → 时长文本（1/6 → 「10分」，1.5 → 「1小时30分」）。
function Time.FormatHours(hours)
    return Time.FormatDuration((tonumber(hours) or 0) * Time.HOUR)
end

function Time.ClampOfflineDelta(rawDelta)
    return math.max(0, math.min(Time.OFFLINE_CAP, tonumber(rawDelta) or 0))
end

return Time
