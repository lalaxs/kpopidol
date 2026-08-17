# 偶像经纪公司经营游戏 · 可执行实施指南

> ## ⚠️ 本文已过时（2026-08-15）
>
> **请勿按本文实现或修改代码。**  
> - 玩法权威：`docs/玩法规则.md`  
> - 编码规格权威：`docs/design/system-spec.md`  
> - 架构拆分清单：`docs/design/refactor-plan.md`  
>
> 本文描述的是已作废的旧模型：`Simulation.lua` 企划/部门升级/一键发行、底栏「大厅」、`DAY_SECONDS` 旧时钟等。  
> 现行主路径是 `IdolCompany.Domain.SimulationFacade` + 命令网关 + `UI/M2Pages`。  
> 下文仅作历史参考，数字与 API **全部不可信**。

---

# （历史存档）偶像经纪公司经营游戏 · 可执行实施指南

> 文档性质：~~面向 AI 开发者的落地执行规范~~ **历史存档**  
> 基于代码：~~`/workspace/scripts/IdolCompany/`~~ 旧 `Simulation.lua`  
> 参考风格：开罗游戏《游戏发展国》——决策驱动、等待推进、无即时操作  
> 屏幕方向：竖屏手机（portrait）

---

## 1. 核心设计原则

### 1.1 玩家行为模型

```
玩家做决策 → 系统自动执行 → 等待真实时间 → 查看结果 → 做下一个决策
```

- 玩家**不需要**持续盯着屏幕
- 玩家**不需要**点击进度条或手动操作
- 玩家**只需要**在关键节点做选择（选概念、分配预算、选中心成员）
- 所有活动在后台自动完成，完成后通知玩家

### 1.2 时间节奏（对应 `Simulation.lua` 中的 `DAY_SECONDS`）

| 活动 | 现实时长 | 游戏内含义 |
|------|---------|-----------|
| 1 个游戏日 | 6 小时（21600秒） | 日常运营周期，自动结算工资 |
| 单曲制作 | 30 分钟～2 小时（1800～7200秒，随制作规模和团体能力浮动） | 录音+编舞+视觉制作，后期可通过养成降低 |
| 回归宣传期 | 2 个游戏日（43200秒） | 打歌节目+粉丝互动 |
| 候选人刷新 | 每 2 个游戏日 | 新练习生出现 |

> 修改方式：将 `Simulation.lua` 第 30 行 `local DAY_SECONDS = 30` 改为 `local DAY_SECONDS = 21600`  
> 将 `StartProject` 中 `duration = 90` 改为 `duration = 64800`

---

## 2. 竖屏布局规范

### 2.1 屏幕分区（基于 `main.lua` 中的 `ROOM_HOTSPOTS`）

```
┌─────────────────────┐  ← 屏幕顶部
│  状态栏（固定）       │  高度 12%
│  现金 / 粉丝 / 天数   │
├─────────────────────┤
│                     │
│   房间视图（主区域）  │  高度 58%
│   NanoVG 渲染区域    │
│   当前激活房间的      │
│   角色动画在此显示    │
│                     │
├─────────────────────┤
│  信息面板（可滚动）   │  高度 18%
│  当前房间的操作卡片   │
├─────────────────────┤
│  底部导航栏（固定）   │  高度 12%
│  大厅 招募 制作 排行  │
└─────────────────────┘  ← 屏幕底部
```

### 2.2 底部导航对应 `activePage_` 变量

| 标签 | `activePage_` 值 | 主要功能 |
|------|-----------------|---------|
| 大厅 | `"lobby"` | 查看房间状态，切换房间 |
| 招募 | `"recruit"` | 签约练习生 |
| 制作 | `"production"` | 启动/发行单曲企划 |
| 排行 | `"rank"` | 查看榜单与历史成绩 |

> 当前代码已有 `PAGE_NAMES` 表和 `SelectPage` 函数，直接复用。

### 2.3 房间切换（大厅页内）

大厅页顶部显示两个可点击的房间热区（对应 `ROOM_HOTSPOTS`）：

| 房间 | `activeRoom_` 值 | 信息面板内容 |
|------|-----------------|------------|
| 代表办公室 | `"office"` | 公司状态、当前企划进度 |
| 综合练习室 | `"practice"` | 团体状态、职能分配 |

---

## 3. 核心游戏循环（完整流程）

### 阶段 1：招募练习生

**触发条件**：玩家进入「招募」页  
**玩家操作**：查看 5 名候选人卡片，点击「签约」  
**系统行为**：扣除签约费，成员加入 `simulation_.members`  
**等待时间**：无（即时）  
**代码入口**：`Simulation:SignCandidate(index)`

候选人卡片显示字段（来自 `RandomCandidate`）：
- 姓名、特长（specialty）、潜力值（potential）
- 四项核心能力：vocal / dance / rap / stage（各显示进度条）
- 签约费 + 月薪

### 阶段 2：组建团体

**触发条件**：签约 ≥ 2 名成员，进入「大厅→练习室」  
**玩家操作**：点击「成立团体」，然后为每个职能分配成员  
**系统行为**：创建 `simulation_.team`，自动分配初始职能  
**等待时间**：无（即时）  
**代码入口**：`Simulation:CreateTeam()`，`Simulation:CycleRole(roleKey)`

职能列表（来自 `ROLES`）：
- 队长（variety）、主唱（vocal）、主舞（dance）、主Rap（rap）、中心（stage）

### 阶段 3：启动单曲企划

**触发条件**：团体已成立，进入「制作」页  
**玩家操作**：
1. 选择概念（4 选 1，来自 `CONCEPTS`）
2. 选择中心成员
3. 选择宣传路线（3 选 1，来自 `PROMOTION_ROUTES`）
4. 分配制作预算 + 宣传预算
5. 点击「批准企划」

**系统行为**：扣除总预算，`simulation_.project` 开始计时  
**等待时间**：15 分钟（`duration = 900` 秒）  
**代码入口**：`Simulation:StartProject(...)`

制作期间，「制作」页显示：
```
单曲制作中
[████████░░░░░░░░] 53%
预计完成：约 7 分钟后
```

### 阶段 4：发行单曲

**触发条件**：`project.status == "待发行"`（`Tick` 函数自动触发）  
**玩家操作**：进入「制作」页，点击「立即发行」  
**系统行为**：计算成绩，更新粉丝/现金，写入 `releaseHistory`  
**等待时间**：无（即时结算）  
**代码入口**：`Simulation:ReleaseProject()`

> 设计意图：制作是等待，发行是玩家主动决策的时机。玩家可以选择等待更好的时机发行（未来可扩展：竞争对手回归时间窗口）。

### 阶段 5：查看成绩

**触发条件**：发行后，进入「排行」页  
**显示内容**（来自 `releaseHistory`）：
- 数字综合周榜排名
- 独立听众数 / 实体销量
- 净利润 / 新增粉丝
- 本次使用的概念 + 宣传路线

---

## 4. 数据结构（直接对应现有代码）

### 4.1 成员（`simulation_.members[i]`）

```lua
{
  id = number,          -- 唯一 ID
  name = string,        -- 姓名
  style = string,       -- 风格偏好（"清爽流行" 等）
  specialty = string,   -- 特长标签
  potential = number,   -- 潜力值 58-95
  signingFee = number,  -- 签约费
  salary = number,      -- 日薪
  stats = {
    vocal, dance, rap, stage, variety, creation  -- 各 0-99
  },
  roles = { string }    -- 当前担任的职能 key 列表
}
```

### 4.2 企划（`simulation_.project`）

```lua
{
  title = string,           -- 企划标题
  productionBudget = number,
  promotionBudget = number,
  concept = CONCEPTS[i],    -- 选定的概念
  center = member,          -- 中心成员
  route = PROMOTION_ROUTES[i],
  elapsed = number,         -- 已过秒数
  duration = number,        -- 总时长（秒）
  status = "制作中" | "待发行"
}
```

### 4.3 发行记录（`simulation_.releaseHistory[i]`）

```lua
{
  title, listeners, sales, rank,
  revenue, profit, fanGain,
  quality, concept, route, center
}
```

---

## 5. UI 组件实现规范

### 5.1 制作页布局（portrait 竖屏）

```
┌─────────────────────┐
│ 制作                 │  ← 页面标题
├─────────────────────┤
│ [当前企划状态卡片]    │  ← 有企划时显示进度；无企划时显示"新建企划"
├─────────────────────┤
│ 概念选择             │  ← 4 个横向滚动卡片
│ [青春校园][夏日活力]  │
│ [梦幻浪漫][强势竞技]  │
├─────────────────────┤
│ 中心成员             │  ← 成员列表，单选
├─────────────────────┤
│ 宣传路线             │  ← 3 个选项按钮
├─────────────────────┤
│ 预算分配             │  ← 两个预设档位按钮（低/高）
├─────────────────────┤
│ [批准企划]           │  ← 主操作按钮
└─────────────────────┘
```

### 5.2 进度条组件（制作期间）

```lua
-- 在 BuildProductionContent() 中添加
local progress = project.elapsed / project.duration
local remainSeconds = math.ceil(project.duration - project.elapsed)
local remainMinutes = math.ceil(remainSeconds / 60)

UI.Panel {
  children = {
    UI.Label { text = "制作进度" },
    -- 进度条：用 backgroundColor 宽度比例模拟
    UI.Panel {
      width = "100%", height = 8,
      backgroundColor = COLORS.disabled,
      children = {
        UI.Panel {
          width = string.format("%d%%", math.floor(progress * 100)),
          height = 8,
          backgroundColor = COLORS.primary,
        }
      }
    },
    UI.Label { text = string.format("约 %d 分钟后完成", remainMinutes) }
  }
}
```

### 5.3 候选人卡片（招募页）

每张卡片竖向排列，包含：
1. 姓名 + 特长标签（横排）
2. 四项能力进度条（vocal/dance/rap/stage）
3. 潜力值 chip
4. 签约费 + 「签约」按钮

---

## 6. 时间系统修改清单

以下是将游戏从"30秒一天"改为"5分钟一天"的最小改动：

**文件：`/workspace/scripts/IdolCompany/Simulation.lua`**

```lua
-- 第 30 行，修改：
local DAY_SECONDS = 300  -- 原为 30，改为 300（5分钟）

-- StartProject 函数中，修改 duration：
duration = 900,  -- 原为 90，改为 900（15分钟）
```

**文件：`/workspace/scripts/main.lua`**

`GetTimeText()` 的显示文本需同步更新，改为显示分钟：

```lua
function Simulation:GetTimeText()
  local remainSeconds = math.max(0, math.ceil(DAY_SECONDS - self.dayElapsed))
  local remainMinutes = math.ceil(remainSeconds / 60)
  return "第 " .. self.day .. " 天 · 距日结 " .. remainMinutes .. " 分钟"
end
```

---

## 7. 未来可扩展的主动交互（暂不实现）

以下功能**不在当前版本范围内**，记录供后续迭代：

- 打歌节目现场互动（选歌单、应援口号）
- 粉丝签售会（限时点击事件）
- 练习室训练加速（消耗资源换取能力提升）
- 经纪人与成员的对话事件（随机事件卡）

---

## 8. 实施优先级

| 优先级 | 任务 | 涉及文件 |
|--------|------|---------|
| P0 | 修改时间常量（DAY_SECONDS=300, duration=900） | `Simulation.lua` |
| P0 | 制作页添加进度条组件 | `main.lua` |
| P1 | 候选人卡片添加能力进度条 | `main.lua` |
| P1 | 状态栏固定显示现金/粉丝/天数 | `main.lua` |
| P2 | 排行页显示历史发行记录列表 | `main.lua` |
| P2 | 发行后弹出结算卡片 | `main.lua` |
