# IDOL LAB · 可编码系统说明书

> **用途**：给开发 / AI Agent 直接落代码的规格书。  
> **权威层级**：玩法语义以仓库 **`docs/玩法规则.md`** 为准（本工程无根目录 `玩法规则.md`；若他仓有根目录副本须与 `docs/` 同步，避免双文件漂移）。  
> 本文件补齐**数据模型、状态机、命令、UI 入口、里程碑与首版数字**。  
> **冲突处理**：语义冲突 → 改本文件或先改玩法规则再同步本文件；数字标「原型」可调，但改动需回写本文件。  
> **旧实现**：`Simulation.lua` 旧企划/再版/部门升级/一键发行等**全部作废**，不做存档迁移。  
> **更新日期**：2026-08-15

---

## 0. 交付边界（定稿）

| 项 | 定稿 |
|----|------|
| 目标 | 完整主链路可玩；按里程碑交付 |
| 第一里程碑 | `准备发行 → 筹备 → 手动公开 → ≥1 场打歌 + 被动销量 → 双轨总结`（可赠人/曲，状态机必须真） |
| 运行模式 | **先本地单机**；再挂现有 Server |
| 旧档 | **全部作废** |
| 屏幕 | 竖屏优先（手机壳 max-width ≈ 480）；首版不做横屏 |
| UI | 逻辑正确 + 可用 UI；术语必须对齐 |
| 时间 | 现实 1 秒 = 游戏 1 秒；调试可隐藏倍速 |
| 离线 | **统一最多结算 8 小时**；公开永不自动 |
| 加速道具/广告 | 首版不做 |
| 联网榜 | 先本地假对手；真跨玩家后置 |
| 表现 | 色块/小人；歌曲无音频；LUMEN 方块风延续 |
| 默认 `debugSeed` | **`BootstrapNewGame` 默认 `debugSeed=true`**（6 人 + 3 员工 + 8 已录曲 + 资金缓冲）；`false` 留给正式开局 |
| 底栏文案 | **房间 / 排名 / 招募 / 制作 / 组合**（禁用「大厅」） |
| M2 调试 +prep | **允许**；仅 `flags.debugSeed` 或调试菜单可见，正式包隐藏 |

---

## 1. 系统拆分

### 1.1 模块一览

```
scripts/
  main.lua                         # 入口：UI 壳、Tick、存档粘合
  IdolCompany/
    Core/
      Id.lua                       # id 生成
      Time.lua                     # 真实时间、离线追算、日切
      MathUtil.lua
    Data/
      Catalogs.lua                 # 词条池、节目池、特质、老师表、投入档等静态表
      Schema.lua                   # 默认公司状态工厂
    Domain/
      CompanyService.lua           # 资金/粉/口碑/灵感/日薪
      IdolService.lua              # 偶像生成、状态、档案
      RecruitService.lua           # 试镜
      GroupService.lua             # 多团、担当、改团
      PracticeService.lua          # 练习安排、老师、筹备推进
      RoomService.lua              # 房间位置、扩建
      StaffService.lua             # 制作员工、研究、词条
      ProductionService.lua        # 做曲、四维、曲类
      SongLibraryService.lua       # 曲库状态、录音
      ReleaseService.lua           # 准备发行、Part、公开、占用
      PromotionService.lua         # 宣发窗、节目表、打歌结算、销量轨
      RankingService.lua           # 三轨榜（本地假对手）
      SimulationFacade.lua         # 对外统一 API（替代旧 Simulation）
    Persistence/
      SaveRepository.lua           # 本地 JSON 存档
    Net/                           # 里程碑 7 再挂
      ...
    UI/                            # 可渐进从 main 拆出
      ...
```

> 首版允许先落在较少文件（如 `Domain/*.lua` 合并），但**领域边界与命令名必须按本说明书**，避免再次长成单文件巨石。

### 1.2 五层领域

| 层 | 模块 | 核心对象 |
|----|------|----------|
| 公司 | Company / Room / Staff | cash, fans, reputation, inspiration, rooms, payroll |
| 角色 | Idol / Recruit | stats8, style, personality, condition, traits, personalFans, roomId |
| 组合 | Group | members≤5, form, groupStyle, roles, groupFans, debuted |
| 作品 | Staff / Tag / Song | inspiration, tag库存, song 四维/表演结构/曲库状态 |
| 发行 | ReleasePlan / Promotion | 主打/B-side, Part, prep, 公开, 双轨, 通告 |

### 1.3 绝不能混的概念（实现禁令）

| 概念 | 编码名建议 | 禁止 |
|------|------------|------|
| 歌曲 | `Song` | 不要叫 Activity/Project |
| 发行物/计划 | `ReleasePlan` | 不要用模糊 `release` 概括全流程 |
| 出道/回归公开 | `PublishDebut` / `PublishComeback` | 禁止 auto publish |
| 宣发窗口 | `PromoWindow` | 不是「准备发行」 |

文案与枚举禁止只用「发行」一词概括全程。

---

## 2. 全局时间与 Tick

### 2.1 时钟

```lua
-- 权威：本地单机用 os 时间戳（秒）
company.now = unixSeconds
company.lastTickAt = unixSeconds
company.dayKey = "YYYY-MM-DD"  -- Asia/Shanghai；单机可用本地日
```

- **1:1 真实时间**推进。
- 每次 `Tick(now)`：`dt = min(now - lastTickAt, 8*3600)`，再分段推进子系统。
- 离线追算与在线同一套 `Advance(dt)`；超过 8h 的部分**丢弃**。
- **公开永不在 Advance 中自动触发。**

### 2.2 日切（DayRollover）

触发：`dayKey` 变化时一次。

| 处理 | 行为 |
|------|------|
| 日薪 | 扣 `sum(所有偶像日薪 + 员工日薪 + 老师日薪)`；允许 cash 为负 |
| 今日词条次数 | 每名员工 `dailyTagUsed = 0`，重算 `dailyTagLimit` |
| 周舞台 | 若跨自然周，归档上周分、重置本周累加（首版展示用） |

### 2.3 Advance 顺序（每段 dt）

```
1. DayRollover if needed
2. PracticeService.Advance      -- 属性、状态、筹备
3. StaffService.Advance         -- 灵感产出
4. ProductionService.Advance    -- 做曲计时完成
5. SongLibraryService.Advance   -- 录音计时完成
6. PromotionService.Advance     -- 通告到点结算、销量被动
7. ConditionRecovery.Advance    -- 无安排自然恢复 / 伤病计时
8. RankingService.RefreshSoft   -- 可选节流
9. lastTickAt = now
```

---

## 3. 数据模型

### 3.1 根状态 `CompanyState`

```lua
CompanyState = {
  version = 2,                    -- 新档版本；旧档拒绝加载
  companyId = string,
  name = string,
  createdAt = number,
  now = number,
  lastTickAt = number,
  dayKey = string,

  resources = {
    cash = number,                -- 可负
    fans = number,                -- 公司总粉
    reputation = number,          -- 口碑
    inspiration = number,         -- 灵感值
  },

  rooms = {
    office = { id = "office" },
    practice = { rooms = { PracticeRoom, ... } }, -- 1~4
    studio = { id = "studio" },
    classroom = { id = "classroom" },
    lounge = { id = "lounge" },
  },

  idols = { [idolId] = Idol },
  staff = { [staffId] = Staff },
  teachers = { [teacherId] = Teacher },
  groups = { [groupId] = Group },
  songs = { [songId] = Song },
  tags = TagInventory,
  releases = { [releaseId] = ReleasePlan },
  schedules = { Schedule[] },     -- 练习/录音/休息等进行中任务
  audition = AuditionSession|nil,
  rankings = RankingState,
  notices = string[],             -- 可选短消息
  flags = {
    debugSeed = boolean,          -- 试玩种子
  },
}
```

### 3.2 开局种子（原型试玩，首版默认可开）

| 字段 | 值 |
|------|-----|
| cash | 280_000 |
| fans | 1_200 |
| reputation | 35 |
| inspiration | 5 |
| practiceRooms | 1（容量 6） |
| idols | 6 名已签约练习生 |
| staff | 制作人1 + 作曲1 + 作词1 |
| songs | 8 首 **空闲已录** 种子曲 |
| groups | 0（玩家自建）或调试可预建 1 团 |

正式收紧开局时砍赠曲/人，但保留 `flags.debugSeed` / 调试命令可灌最短闭环数据。

### 3.3 Idol

```lua
Idol = {
  id, name, gender,               -- "F"|"M"
  stats = {
    looks, vocal, dance, stage, rap, eq, iq, creative  -- 1~99
  },
  style = "pure"|"cute"|"sexy"|"cool",  -- 清纯/可爱/性感/帅气
  personality = "airhead"|"diligent"|"gentle"|"confident"|"steady"|"energetic"|"reserved", -- 固定一枚
  traits = { "stage_monster"|"fragile"|"everyman"|"diehard", ... }, -- 1~2
  condition = {
    health = 0~100,
    mood = 0~100,
    stamina = 0~100,
    injuryUntil = number|nil,     -- unix；非空则强制恢复态
  },
  personalFans = number,
  dailySalary = number,
  signingFeePaid = number,
  groupId = string|nil,           -- 首版禁止跨团
  roomId = string,                -- office/practice_1/studio/classroom/lounge
  debuted = boolean,              -- 随团出道或个人标记
  status = "idle"|"training"|"resting"|"recording"|"producing"|"injured",
}
```

**风格 UI 文案**：清纯 / 可爱 / 性感 / 帅气。  
**性格 UI 文案**：天然呆 / 刻苦 / 温柔 / 自信 / 稳重 / 元气 / 内敛。每人固定一枚，档案特性标签首位。  
**禁止**：把「宣发」做成偶像属性字段。

### 3.4 Group

```lua
Group = {
  id, name,
  memberIds = { idolId... },      -- 1~5
  form = "solo"|"girl"|"boy"|"mixed",  -- 由性别自动判定
  groupStyle = "pure"|"cute"|"sexy"|"cool",
  roles = {                       -- 担当；可多选 per member
    -- idolId = { "leader","main_vocal","sub_vocal","visual","center","rap","main_dance","sub_dance","ace" }
  },
  groupFans = number,
  debuted = boolean,
  currentReleaseId = string|nil,  -- 进行中的发行计划（筹备或宣发）
  chemistry = number,             -- 缓存展示
}
```

**担当唯一性**：

| 担当 | 唯一 |
|------|------|
| leader, main_vocal, visual, center, rap, main_dance, ace | 是 |
| sub_vocal, sub_dance | 否（可多人） |

担当**不自动写 Part**。

### 3.5 Staff（制作员工）

```lua
Staff = {
  id, name,
  job = "producer"|"composer"|"lyricist",
  style = "pure"|"cute"|"sexy"|"cool",  -- 擅长风格，离散不升级
  attrs = { muse, craft, mastery },     -- 灵感/技艺/造诣 ~20~99
  level = number,                       -- 升级涨三维与日薪
  dailySalary = number,
  assignment = "research"|"rest",
  dailyTagUsed = number,
  dailyTagLimit = number,               -- 由造诣推导
  busyReleaseSongId = string|nil,       -- 制作席占用
}
```

工位上限 = **最多 6 名** staff。

### 3.6 Teacher

```lua
Teacher = {
  id, name,
  subject = "vocal"|"dance"|"stage"|"rap",  -- 声乐/编舞/舞台/说唱
  level = number,                           -- 加成 level*15%
  dailySalary = number,
  signingFee = number,
  practiceRoomId = string|nil,              -- 分配到的练习室；每室 1 名
}
```

固定表：

| 科目 | 日薪 | 签约费 |
|------|------|--------|
| vocal | 4500 | 30000 |
| dance | 4800 | 33000 |
| stage | 5000 | 36000 |
| rap | 4600 | 32000 |

### 3.7 TagInventory

```lua
TagInventory = {
  genre = { { id, name, rarity="normal"|"rare", styleBias, count } , ... },
  theme = { ... },
  texture = { ... },
  mood = { { id, name, level=1~5, exp } , ... },  -- 不耗次数
}
```

- 曲风 / 主题 / 质感：制作消耗 `count`。  
- 情绪：不耗次数；养成花 **1 灵感 + 8000 金**，最高 Lv5。  
- 文案禁止「抽卡/奖池/卡池」；用「今日词条产出 / 今日剩余」。

### 3.8 Song

```lua
Song = {
  id, title,
  axes = { genreId, themeId, textureId, moodId },
  tier = 1~6,                       -- 投入档
  credits = { producerStaffId, composerId, lyricistId }, -- composer/lyricist 可为 staff 或 idol
  dims = { melody, lyric, arrange, hook },  -- 四维
  quality = number,
  grade = string,                   -- 字母档
  internalClass = string,           -- 玩家不可见：earworm/slowburn/...
  performance = { vocal=0~100, dance=0~100, rap=0~100 }, -- 合计 100
  state = SongState,
  ownerReleaseId = string|nil,      -- 占用的发行计划
  createdAt, recordedAt,
}
```

**SongState 枚举**：

```
producing → demo_ready → recording → library_idle → locked_in_release
                              ↘（仅筹备取消）回到 library_idle
已公开或正常结束后保持 locked，永不可回库
```

### 3.9 ReleasePlan（发行物）

```lua
ReleasePlan = {
  id,
  groupId,
  type = "single"|"mini"|"full",    -- 单曲专辑/迷你/正规
  title,
  windowDays = 1|3|5|7,
  prepFee = number,
  titleSongId,                      -- 恰好 1 主打
  bsideSongIds = { ... },
  parts = { [idolId] = percent },   -- 合计 100；允许 0
  prep = {
    vocal = 0~100,                  -- 字段名 vocal；**UI 文案必须写「演唱训练筹备」**（含唱/说向备战，勿让玩家以为只练唱功维）
    dance = 0~100,                  -- 字段名 dance；**UI 文案必须写「舞蹈筹备」**
  },
  state = ReleaseState,
  kind = "debut"|"comeback"|nil,    -- 公开时写入
  publishedAt = number|nil,
  windowEndsAt = number|nil,
  promo = PromoWindowState|nil,
  summary = ReleaseSummary|nil,
}
```

**发行类型约束**：

| type | 主打 | B-side 数 |
|------|------|-----------|
| single | 1 | 0~1 |
| mini | 1 | 2~4 |
| full | 1 | 5~8 |

筹备费（固定，不乘天数）：single 28000 / mini 48000 / full 88000。

**ReleaseState**：

```
planning(UI临时) → preparing → published → ended
                     ↘ cancelled（仅 preparing；曲回库；退 50% 筹备费）
```

公开门槛：`(prep.vocal + prep.dance) / 2 >= 40`。  
手动 `Publish` 后：`state=published`，生成节目表，启动双轨。

### 3.10 PromoWindowState

```lua
PromoWindowState = {
  shows = { ShowSlot... },          -- 打歌按真实星期 + 电台/综艺
  booked = { bookingId... },        -- 已报名未上场 ≤3（按本 release）
  stage = {
    sessions = number,
    numberOnes = number,
    fanGain = number,
    heat = number,
  },
  sales = {
    units = number,
    revenue = number,
    curve = {...},                  -- 可选
  },
  memberReports = { ... },
}
```

### 3.11 ShowSlot / Booking

```lua
ShowSlot = {
  id, releaseId,
  category = "music_show"|"radio"|"variety",
  programId, name,
  startAt,                          -- unix
  difficulty = number,
  fee = number,
  status = "open"|"booked"|"done"|"missed"|"cancelled",
}

Booking = {
  id, showId, releaseId, bookedAt, feePaid,
  cancelableUntil = startAt - 3600, -- 开场前 1 小时
}
```

### 3.12 Schedule（房间执行）

```lua
Schedule = {
  id,
  kind = "practice"|"rest"|"record"|"produce",
  idolIds = { ... },                -- practice/rest
  songId = string|nil,              -- record/produce
  roomId,
  target = PracticeTarget|nil,      -- 练唱/舞/...
  intensity = "free"|"easy"|"normal"|"hard",
  startedAt, endsAt,
  meta = table,
}
```

练习时长仅：**1h / 2h / 4h**；到期自动停，不循环。

---

## 4. 状态机（主链路）

### 4.1 全链路

```
招募签约 → 建团贴担当
    → 员工研究攒灵感 → 今日词条 → 制作新曲(≤2)
    → demo_ready → 录音 → library_idle
    → 准备发行(选类型/曲/主打/窗/付费/Part)
    → preparing：练习推进 prep.vocal / prep.dance
    → 均值≥40% → 手动公开(debut|comeback)
    → published：舞台轨(手动报名) + 销量轨(被动)
    → ended：双轨总结；曲 locked 不可复用
```

### 4.2 Song 状态机

| 从 | 事件 | 到 | 副作用 |
|----|------|-----|--------|
| (无) | StartProduction | producing | 扣费、占席、耗词条 |
| producing | Advance 到期 | demo_ready | 揭晓四维/评级；无粉丝评论 |
| demo_ready | StartRecording | recording | 扣 15000，4h |
| recording | Advance 到期 | library_idle | 四维微调 + 重算曲类/评级 |
| library_idle | BindToRelease | locked_in_release | 写入 ownerReleaseId |
| locked_in_release | CancelRelease(仅 preparing) | library_idle | 清 owner |
| locked_in_release | Publish 或 End | locked_in_release | 永久占用 |

### 4.3 Release 状态机

| 从 | 事件 | 到 | 条件/副作用 |
|----|------|-----|-------------|
| — | CreateReleasePlan | preparing | 校验曲数/主打/Part/现金；占曲；扣筹备费 |
| preparing | TrainPractice | preparing | 推进 prep |
| preparing | CancelRelease | cancelled | 曲回库；退 50% 筹备费 |
| preparing | PublishDebut/Comeback | published | 均值≥40；生成窗与节目表 |
| published | BookShow / SettleShow / SalesTick | published | |
| published | EndWindow / Timeout | ended | 写 summary；清 currentReleaseId |

### 4.4 禁止转移

- 任何 `auto_publish`
- `ended` / `published` 后解绑曲回库
- 多主打
- 一曲进两个 ReleasePlan

---

## 5. 核心公式（可编码）

### 5.1 日薪 / 签约

**偶像**（八维均值 `avg`；有稀有向特质 rareMul）：

```
rareMulSign = hasRareTrait and 1.35 or 1.0
rareMulSalary = hasRareTrait and 1.2 or 1.0
signingFee = round((7000 + avg*160) * rareMulSign / 100) * 100
dailySalary = round((900 + avg*28) * rareMulSalary / 50) * 50
```

**制作员工**：底薪职位 base（producer 14000 / composer 11000 / lyricist 10000）× `(0.8 + level*0.07 + avg三维/400)`。升级日薪 ×1.06。

### 5.2 练习

```
gainPerHour = intensity.gain * (0.7 + mood/200 + iq/500) * 1.1
if matchingTeacher: gainPerHour *= (1 + teacher.level * 0.15)

-- 每小时属性
stat += gainPerHour
-- 若团处于 preparing 且目标映射筹备：
prepKey = vocal|rap → prep.vocal; dance → prep.dance
prep[key] += gainPerHour * 1.8
```

强度表：

| intensity | gain | staminaCoef | risk/h |
|-----------|------|-------------|--------|
| free | 0.85 | 0.55 | 0.04 |
| easy | 0.55 | 0.35 | 0.02 |
| normal | 1.0 | 0.7 | 0.06 |
| hard | 1.55 | 1.25 | 0.14 |

消耗/小时（fragile ×1.3）：

```
stamina -= staminaCoef * 5
mood    -= staminaCoef * 2
health  -= staminaCoef * 0.6
```

伤病：`random() < risk*hours` 且 `(stamina<35 or health<40)` → `injuryUntil = now + random(2h,6h)`，强制休息态。  
体力≤5：中断当前 practice 安排。

无安排自然恢复/小时：stamina+6, mood+4, health+1.5。

### 5.3 灵感与词条

```
ratePerHour = jobBase * (0.35 + muse/55) * (0.55 + morale/200)
-- jobBase: producer 0.55, composer 0.7, lyricist 0.65
-- 仅 assignment=="research"
inspiration += ratePerHour * hours
```

今日词条：`inspiration >= 1` → 扣 1 → 按职位与擅长风格 roll 标签；造诣影响稀有与 `dailyTagLimit`。

情绪：解锁即可反复选用，**不可养成**，四维不吃情绪等级。

### 5.4 做曲四维（原型）

```
tagBias = sum(TagDimBias(genre/theme/mood/texture))
-- 稀有：只在该词条已有正维向上 +1，最多两维
emergence = MatchEmergence(genre, theme, mood, texture)
recipeDims = RecipeDimBonus(emergence, tagBias)   -- 按当前词条形状放大
staff = { melody=composer, lyric=lyricist, arrange=producer, hook=mean(staff) }

dim = staff*0.40 + tagBias*1.5 + recipeDims + tier*4.5 ± 2
-- 无固定底数
quality = mean(dims) - imbalanceSoftPenalty
grade = map(quality)  -- D~S 等
internalClass = classify(dims)  -- 玩家不可见：12 类
performance = biasFromGenre(genre)  -- 唱跳说合计 100
```

完整成曲大约：班底 40% / 词条形状 15% / 涌现 30% / 档位 15%。词条比形状不比强弱。

投入档：

| tier | name | fee | hours |
|------|------|-----|-------|
| 1 | 样带试制 | 18000 | 2 |
| 2 | 基础企划 | 30000 | 3 |
| 3 | 标准制作 | 45000 | 4.5 |
| 4 | 精修混音 | 62000 | 6 |
| 5 | 豪华企划 | 88000 | 7.5 |
| 6 | 殿堂工程 | 120000 | 9 |

同时 `producing` ≤ **2**。  
席位：制作人=员工；作曲/作词=员工或 creative≥55 的偶像。  
录音完成：arrange+6, melody+2, lyric+2, hook+3，重算 class/grade。

### 5.5 化学反应 / 适配

```
chemistry = skillMean*0.75 + styleFit*25
-- skillMean：唱跳台风说唱外貌加权
-- 展示用；进曲团适配；不进舞台完成度主公式
```

### 5.6 舞台完成度与涨粉

主打表演权重：`wV,wD,wR = performance.vocal/dance/rap / 100`。

```
skill = vocal*wV + dance*wD + rap*wR
prepFactor = 0.55 + 0.45 * ((wV+wR)*prep.vocal/100 + wD*prep.dance/100)
moodFactor = 0.82 + mood/400 + health/500
traitMul = has(stage_monster) and 1.08 or 1
completion = clamp(round((skill*0.55 + stage*0.45) * prepFactor * moodFactor * traitMul), 1, 99)
```

个人涨粉方向：

```
weight = partPercent/100 * looksEfficiency(looks) * completionFactor * traitFanMul
-- 路人缘/死忠磁铁修正 traitFanMul
```

团完成度：成员 completion 按 Part 加权。

打歌场次分（原型）：

```
score = avgComp*0.55 + prepAvg*0.2 + fit*0.15 + liveBoost*0.4 + rand - diff*0.12
```

一位：绝对分阈值（可配置常量）；计入 numberOnes、周舞台分、额外粉。

### 5.7 销量轨（首版可简）

按小时被动：

```
thickness = f(bsideCount, bsideQualityMean)
heat = f(titleQuality, stage.heat, fit, hook)
salesDelta = base * thickness * heat * classSalesMul * windowDecay
revenueDelta = salesDelta * priceUnit
fansCompany += salesDelta * k1
groupFans += salesDelta * k2
-- 示意分账：销量向 70% 公司粉口径 / 30% 团粉（实现时拆字段）
```

舞台热度间接抬 heat；接通告不直接改写销量主公式系数表以外的东西。

### 5.8 改团成本（已出道）

```
fee = 35000
reputation -= 4   -- 解散/换人基准
groupFans *= 0.92
-- 加人：reputation -= 2
未出道：fee=0，无口碑粉惩罚
有进行中 release：禁止解散
```

---

## 6. 命令列表（Command API）

所有写操作走 `CommandGateway:Execute(name, payload) -> ok, message, result`。  
本地：直接调 Domain。联网后：同名命令打到 Server。

### 6.1 系统

| Command | Payload | 说明 |
|---------|---------|------|
| `BootstrapNewGame` | `{ debugSeed?: bool }` | 新档；默认试玩种子 |
| `Tick` | `{ now?: number }` | 推进；UI 每帧/秒调 |
| `SetDebugSpeed` | `{ mul:number }` | 仅调试 |
| `ExportState` / `ImportState` | | 存档 |

### 6.2 招募

| Command | Payload |
|---------|---------|
| `StartAudition` | `{ tier: "normal"|"high" }` |
| `SignTrainee` | `{ cardIndex: number }` |
| `EndAudition` | `{}` |

- normal 开场费 18000；high 42000。  
- 付费后 9 卡全开；可签多人；End 后未签作废。

### 6.3 组合

| Command | Payload |
|---------|---------|
| `CreateGroup` | `{ name, memberIds, groupStyle, roles }` |
| `RenameGroup` | `{ groupId, name }` |
| `SetGroupRoles` | `{ groupId, roles }` |
| `AddGroupMember` | `{ groupId, idolId }` |
| `RemoveGroupMember` | `{ groupId, idolId }` |
| `DisbandGroup` | `{ groupId }` |

校验：人数 1~5；未入团；无跨团；进行中 release 不可解散；出道后扣费损口碑。

### 6.4 房间 / 练习 / 老师

| Command | Payload |
|---------|---------|
| `ExpandPracticeRoom` | `{}` | 6万，≤4 间 |
| `HireTeacher` | `{ subject }` |
| `AssignTeacher` | `{ teacherId, practiceRoomId }` |
| `StartPractice` | `{ idolIds|groupId, target, intensity, hours:1|2|4, roomId }` |
| `StartRest` | `{ idolIds, hours, roomId=lounge }` |
| `CancelSchedule` | `{ scheduleId }` |

练习目标 → 属性 / 筹备映射按玩法规则 §6.2。

### 6.5 制作 / 词条 / 曲库

| Command | Payload |
|---------|---------|
| `HireStaff` | `{ channel: "internal"|"magazine"|"headhunt" }` |
| `SetStaffAssignment` | `{ staffId, assignment }` |
| `TrainStaffAttr` | `{ staffId, attr }` | 资金培训三维之一 |
| `ProduceDailyTag` | `{ staffId, axis? }` | −灵感；轴受职位约束 |
| `StartSongProduction` | `{ tier, genreId, themeId, textureId, moodId, producerId, composerRef, lyricistRef }` |
| `StartRecording` | `{ songId }` |
| `ListSongs` | filter by state |

渠道费：internal 8k / magazine 22k / headhunt 48k。

### 6.6 发行 / 公开

| Command | Payload |
|---------|---------|
| `CreateReleasePlan` | `{ groupId, type, title, windowDays, titleSongId, bsideSongIds, parts }` |
| `CancelReleasePlan` | `{ releaseId }` |
| `PublishRelease` | `{ releaseId }` | 自动判定 debut/comeback |
| `EndPromoWindow` | `{ releaseId }` |

`CreateReleasePlan` 校验：

1. 曲均 `library_idle` 且未占用  
2. 类型曲数  
3. 恰好一首主打  
4. parts 合计 100  
5. cash ≥ prepFee  
6. 该团无进行中 release  

### 6.7 宣发 / 通告

| Command | Payload |
|---------|---------|
| `BookShow` | `{ releaseId, showId }` |
| `CancelBooking` | `{ bookingId }` | 退 50%；开场前 1h 不可 |

Advance 内自动 `SettleShow`。

### 6.8 查询（只读，可非 Command）

```
GetCompanyOverview
GetIdol(id) / GetGroup(id) / GetSong(id) / GetRelease(id)
GetSongLibrary()
GetPracticeRooms()
GetAudition()
GetReport()          -- 顶栏报告：进行中销量、待办通告
GetRankings()
GetOfficeAgenda()
```

---

## 7. UI 入口映射

### 7.1 壳层

```
顶栏：资金 | 公司粉 | 口碑 | 灵感 | 真实时钟 | 报告
底栏：房间 | 排名 | 招募 | 制作 | 组合
```

| 位置 | page id | 职责 |
|------|---------|------|
| 房间 | `rooms` | 上半场景小人；左右切房；下半少按钮→弹窗 |
| 排名 | `rank` | 三轨 |
| 招募 | `recruit` | 试镜 + 未入团列表 |
| 制作 | `produce` | 员工、灵感词条、做曲、曲库 |
| 组合 | `groups` | 多团、准备发行、筹备、公开、宣发看板 |
| 报告 | modal `report` | 进行中发行销量与待办 |

### 7.2 房间

| room id | 名称 | 操作 |
|---------|------|------|
| office | 办公室 | 概况、接节目/档期、跳转组合 |
| practice_n | 练习室 n | 安排练习；扩建 |
| studio | 录音棚 | 选 demo 录音 |
| classroom | 教学室 | 雇老师、分配 |
| lounge | 休息室 | 安排休息 |

首版场景可继续 NanoVG 色块小人；位置与 `idol.roomId` 同步。

### 7.3 关键弹窗/子流

| 流 | 入口 | 步骤 |
|----|------|------|
| 试镜 | 招募 | 选档→付费→9 卡→详情→签约/结束 |
| 建团 | 组合 | 选人→名→团风→担当→确认 |
| 做曲 | 制作 | 四轴+档+三席→确认 |
| 准备发行 | 组合详情 | 类型→选曲→主打→命名→窗天数→付费→Part→进入筹备 |
| 公开 | 组合/发行看板 | 门槛检查→确认→进窗 |
| 接节目 | 办公室/LIVE 看板 | 列表→报名 |
| 偶像档案 | 点小人/卡 | 只读分区（规则 §4.8） |
| 双轨总结 | 窗口结束 | 只读报表 |

### 7.4 术语 UI 强制

| 正确 | 错误 |
|------|------|
| 日薪 | 周薪/月薪 |
| 准备发行 | 模糊「去发行」一步到底 |
| 出道公开/回归公开 | 自动出道 |
| 宣发窗口 | 与准备发行混用 |
| 今日词条产出 | 抽卡/卡池 |
| 空闲已录 | 与 demo 不分 |

---

## 8. 节目池（首版）

### 8.1 打歌（窗内每个匹配真实星期 1 次）

| programId | 名 | 星期 | fee 约 | 备注 |
|-----------|----|------|--------|------|
| tue_more | 周二更秀 | 2 | 8k~12k | 一位可能 |
| wed_champ | 周三冠军秀 | 3 | 10k~14k | |
| thu_channel | 周四频道打歌 | 4 | 12k~16k | 略难 |
| fri_bank | 周五音乐银行 | 5 | 12k~16k | 粉+口碑 |
| sat_center | 周六音乐中心 | 6 | 12k~16k | |
| sun_pop | 周日人气歌谣 | 0 | 14k~18k | 最难、一位含金量高 |

`startAt`：当日 14:00–17:30 随机落点（本地/服务器日历）。

### 8.2 电台 / 综艺

数量：`max(1, min(poolSize, ceil(windowDays * 0.8)))`。  
电台费约 3k~6k；综艺 5k~8k。  
结算简化：电台偏 mood；综艺偏 looks+mood；名曲挑战偏 vocal。

### 8.3 报名约束

- 本 release 已报名未上场 ≤ **3**  
- cash ≥ fee  
- 取消退 50%；`now >= startAt-3600` 不可取消  

---

## 9. 三轨榜（本地）

| 轨 | 对象 | 分数来源 |
|----|------|----------|
| 粉丝总榜 | 公司 | resources.fans |
| 周舞台 | 公司/团（首版公司） | 本自然周打歌分累计 |
| 宣发窗口 | 发行物 | 窗内 heat/sales 综合 |

首版：插入若干 NPC 假对手；纯展示，无发奖。

---

## 10. 存档

```json
{
  "version": 2,
  "savedAt": 123,
  "state": { "...CompanyState" }
}
```

- `version < 2`：拒绝并提示开新档。  
- 保存前先 `Tick(now)` 对齐。  
- 使用现有 `PlayerProfile` 文件沙箱路径习惯即可，key 换新名如 `idol_lab_save_v2.json`。

---

## 11. 废弃清单（禁止迁回）

- 部门升级三部（制作/宣传/发行部）  
- 实体库存 / 再版 / 单张成本  
- 宣传 boost / 舞台曝光购买 buff  
- 概念四选一企划 + 预算双条一键 `StartProject`  
- 3 个虚拟节目纯打分壳（声浪/聚光/安可）替代通告表  
- 单团 MAX_MEMBERS=4、旧 ROLES 轮换即唯一组团  
- 伪日 `DAY_SECONDS=300` 日结倒计时文案  
- 月薪文案  
- 偶像 `promotion` 属性  
- 旧存档迁移  

**可复用**：UI 主题壳、Onboarding/捏脸、Room 小人渲染与拖拽、CommandGateway 形态、Remote 会话骨架（里程碑 7）。

---

## 12. 里程碑与验收

### M0 · 说明书（本文件）
- [x] 系统拆分 / 模型 / 状态机 / 命令 / UI / 数字

### M1 · 数据模型 + 空壳 Facade
- 新 `CompanyState` 工厂、存档 v2、`Tick` 空转、旧 Simulation 脱离主路径  
- 验收：新档创建/保存/加载；拒绝旧档

### M2 · 最短闭环（可赠人/曲）
- 种子默认：**6 人 + 8 空闲已录曲 + 3 员工，可不预置团**  
- M2 验收路径二选一写死实现：**调试一键建团**（推荐）或预置 1 团；本仓库采用 **`DebugEnsureGroup` 一键建团**  
- `CreateReleasePlan`（single）→ Part → 练习或 **`DebugAddPrep`** → `PublishRelease`  
- 生成节目表 → `BookShow` → 到点结算成员完成度/涨粉  
- 销量被动增长 → `EndPromoWindow` / 到期 → 双轨总结  
- 曲 locked；另测 preparing 取消回库 + 退 50% 费  
- **对应最短试玩 7 条验收**

### M3 · 招募 + 建团 + 练习推筹备
- 两档 9 卡试镜、签约、档案  
- 多团创建、担当、形态、改团规则  
- 练习时长/强度/老师/休息室；筹备真实推进到 40%

### M4 · 完整制作
- 员工 6 工位、研究灵感、今日词条、情绪养成  
- 六档做曲、三席、同时 2 首、demo→录音→曲库分态 UI

### M5 · 通告补全 + 三轨榜 + 多团争用
- 打歌全星期 + 电台综艺次数  
- 报告顶栏  
- 本地三轨榜  
- 多团抢房间/档期/资金压力可感

### M6 · 经济与内容打磨
- 开局可切换正式/种子  
- 评论池、总结页完整、数值克制（不暴富）

### M7 · 联网挂接
- 命令上 Server、权威 Tick、日切 Asia/Shanghai  
- 真排行后置开关

---

## 13. 建议代码替换策略

1. **新建** `IdolCompany/Domain/*` + `SimulationFacade.lua`，不要在旧 `Simulation.lua` 上打补丁。  
2. `main.lua` 逐步把 `commandGateway` 指向 Facade；页面按 §7 改 IA（底栏换「组合」，制作与发行职责拆开）。  
3. 旧 `Simulation.lua` 可暂留文件但**不再 require**，确认 M2 通过后删除或移入 `_legacy/`。  
4. 每完成一个里程碑：`lua_lsp` 诊断 → `mcp build` → 预览点验清单。

---

## 14. 待实现时可再调的「非阻塞」项

以下已有暂定，不挡 M2：

- 口碑对通告分的精确修正表  
- 销量曲线精参、价格单元  
- 一位绝对分阈值表  
- 词条完整中文词表（先用精简池）  
- 粉丝分账 70/30 的体感调参  
- 正式开局（非 debugSeed）数值  

---

## 15. 查阅索引

| 想查 | 章节 |
|------|------|
| 交付边界 | §0 |
| 模块拆分 | §1 |
| 时间/Tick | §2 |
| 字段模型 | §3 |
| 状态机 | §4 |
| 公式 | §5 |
| 命令 | §6 |
| UI 入口 | §7 |
| 节目 | §8 |
| 榜 | §9 |
| 存档 | §10 |
| 废弃 | §11 |
| 里程碑 | §12 |

---

**下一步（等你确认后执行）**：按 M1→M2 开工——先落 `CompanyState` + `SimulationFacade` + 最短闭环命令与最小 UI，不做完整制作/招募精修。
