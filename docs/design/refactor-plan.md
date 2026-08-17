# IDOL LAB · 架构拆分实施清单

> **状态**：执行中（2026-08-15）  
> **权威玩法/规格**：`docs/玩法规则.md` + `docs/design/system-spec.md`  
> **过时文档**：`docs/design/implementation-guide.md`（旧 Simulation / 大厅模型，勿再跟）  
> **原则**：命令名与 `CompanyProtocol` / Gateway **保持稳定**；先减负再纵向拆；每步可构建、可冒烟。

---

## 0. 目标与验收

### 0.1 目标结构

```
scripts/
  main.lua                         # Composition Root < 900 行
  server_main.lua
  IdolCompany/
    Core/                          # Id / Time / MathUtil
    Data/                          # Catalogs / Schema
    Domain/
      Shared.lua                   # Ok/Fail/PushNotice/列表与通用计算
      CompanyService.lua           # 开局/日切/资金/Tick 编排片段
      RecruitService.lua           # 试镜
      GroupService.lua             # 多团/担当
      PracticeService.lua          # 练习/休息/老师/扩建/日程推进
      StaffService.lua             # 员工/词条
      ProductionService.lua        # 做曲
      SongLibraryService.lua       # 录音/曲库到期
      ReleaseService.lua           # 准备发行/取消/公开
      PromotionService.lua         # 节目表/打歌/销量/结束
      RankingService.lua           # 三轨榜
      SimulationFacade.lua         # 薄编排 + 对外 API
    Persistence/                   # 后续：Local/Server 存档归位
    Net/                           # 后续：Protocol/Server/Remote*
    UI/
      Shared.lua                   # formatters / chips / footer
      GroupsPage.lua
      ProducePage.lua
      RecruitPage.lua
      RankPage.lua
      ReportPage.lua
      RoomsPanel.lua
      CharacterPage.lua            # 从 main 迁出
      M2Pages.lua                  # 兼容 re-export（过渡）
    _archive/
      Simulation.legacy.lua        # 旧企划模型，禁止 require
```

### 0.2 验收标准

| 项 | 标准 |
|----|------|
| 命令兼容 | `CompanyCommandGateway` / `CompanyProtocol` 命令表不变 |
| 存档 | `version=2` 导入导出仍可用 |
| 主链路 | 招募→组团→做曲/录音→准备发行→筹备→公开→通告→总结 |
| 单文件 | Facade / 单页 UI / main 均 **< 1200 行**（目标 main < 900） |
| 旧栈 | 无 `Simulation.lua` 主路径；main 无未注册旧命令 UI |
| 构建 | `mcp build` 通过；既有 `_m2`～`_m6` smoke 语义不破 |

---

## 1. 阶段总览

| 阶段 | 内容 | 风险 | 状态 |
|------|------|------|------|
| **P0** | 清旧栈 + 文档横幅 + 归档 `Simulation.lua` + 删 main 死代码 | 低 | 进行中 |
| **P1a** | Domain Shared + Release/Promotion 拆出 | 中 | 待做 |
| **P1b** | Production/Staff/Song 拆出 | 中 | 待做 |
| **P1c** | Group/Recruit/Practice 拆出 | 中 | 待做 |
| **P1d** | Company/Ranking + 瘦 Facade + 收缩 `_SyncLegacyViews` | 中 | 待做 |
| **P2a** | M2Pages 按底栏拆页面文件 | 中 | 待做 |
| **P2b** | main 只保留壳；CharacterPage 迁 UI | 中 | 待做 |
| **P3** | Persistence/ + Net/ 目录归位 | 低 | 后置 |
| **P4** | CharacterDrawing 表现拆分 | 低 | 后置 |

---

## 2. P0 — 立刻减负（本轮必做）

### 2.1 任务清单

| # | 任务 | 文件 | 验收 |
|---|------|------|------|
| P0.1 | 写本实施清单 | `docs/design/refactor-plan.md` | 本文 |
| P0.2 | 旧实施指南加过时横幅 | `docs/design/implementation-guide.md` | 顶部 redirect |
| P0.3 | 归档旧 Simulation | `IdolCompany/Simulation.lua` → `_archive/Simulation.legacy.lua` | 无业务 `require` |
| P0.4 | 删除 main 未挂载旧 RoomModal / 旧命令 / 旧页构建 | `scripts/main.lua` | 只保留 M2 + 壳 + 角色编辑 |
| P0.5 | 清理 main 仅旧 UI 使用的 state 变量 | 同上 | 无 `selectedConceptId_` 等 |
| P0.6 | 练习室 Sync 仍用 `simulation_.members`（过渡） | 保留 `_SyncLegacyViews` | 场景不破 |
| P0.7 | build | MCP build | 通过 |

### 2.2 main 删除范围（死代码，无入口）

以下仅被彼此引用，**从未挂到当前底栏/M2 路径**：

- `ROOM_MODAL_CONFIG` / `OpenRoomModal` / `Build*Content`（finance/departments/recruit/roster/brand/office/practice/lounge/studio/storage）
- 旧命令：`RefreshCandidates` / `SignCandidate` / `StartProject` / `UpgradeDepartment` / `CreateTeam` / 长尾运营等
- 旧页：`BuildRecruitPage` / `BuildProductionPage` / `BuildInventoryPage` / `BuildRankPage` / `BuildLobbyContent`
- 旧选择态：`selectedConceptId_` / `selectedRouteId_` / brand 系列

**必须保留**：

- Prototype Modal（`OpenPrototypeModal`，M2 Wizard 依赖）
- `GetM2Context` / `BuildPageContent` / `BuildUI` 壳
- Character 编辑页（后续 P2 再迁）
- 存档 / 联网 / 练习室拖拽 / NanoVG 场景

---

## 3. P1 — Domain 纵向拆分

### 3.1 约定

```lua
-- 每个 Service 只操作 state，不持有全局
-- 签名统一：
Service.Method(sim, payload) -> Ok/Fail 三元组 或 void（Advance 类）

-- Facade 薄委托：
function SimulationFacade:CreateReleasePlan(payload)
    return ReleaseService.CreateReleasePlan(self, payload)
end
```

共享放 `Domain/Shared.lua`：

- `Ok` / `Fail` / `PushNotice`
- `SortedList` / `GetIdolList` / `GetGroupList` / `GetSongList` / `GetReleaseList`
- `PartsSum` / `EqualParts` / `PrepAverage` / `StyleFit` / `LooksEfficiency` / `TraitFanMul` / `HasTrait`
- `FindGenre`

### 3.2 迁移顺序与函数归属

#### P1a ReleaseService + PromotionService

| 归属 | 函数 |
|------|------|
| ReleaseService | `CreateReleasePlan` `CancelReleasePlan` `PublishRelease` |
| PromotionService | `_GenerateShowSchedule` `_MemberCompletion` `_AdvancePromotion` `_SettleShow` `_EndRelease` `BookShow` `CancelBooking` `EndPromoWindow` |
| Facade Tick | `_Advance` 内调用 `PromotionService.AdvancePublished(sim, dt)` |

#### P1b Production / Staff / Song

| 归属 | 函数 |
|------|------|
| StaffService | `HireStaff` `SetStaffAssignment` `TrainStaffAttr` `ProduceDailyTag` `UpgradeMoodTag` + staff 灵感 Advance |
| ProductionService | `StartSongProduction` + producing 到期 |
| SongLibraryService | `StartRecording` + recording 到期 |
| helpers | `CountProducing` `CountStaff` `ResolveCraft` `FindCatalogTag` `TierDef` |

#### P1c Group / Recruit / Practice

| 归属 | 函数 |
|------|------|
| RecruitService | `StartAudition` `SignTrainee` `EndAudition` `GetAudition` |
| GroupService | `CreateGroup`…`DisbandGroup` + `RecomputeChemistry` |
| PracticeService | `StartPractice` `StartRest` `CancelSchedule` `ExpandPracticeRoom` `HireTeacher` `AssignTeacher` + `_AdvanceSchedules` |

#### P1d Company / Ranking / Facade 瘦身

| 归属 | 函数 |
|------|------|
| CompanyService | `BootstrapNewGame` `SwitchStartMode` `SetDebugSpeed` Debug* `_DayRollover` 自然恢复片段 `GetFinancialSummary` `GetCompanyAlerts` |
| RankingService | `GetRankings` `_EnsureRankingNpcs` `GetContentionStatus` |
| Facade | `New/Init` `Import/Export` 只读 API `Tick` 编排 `GetReport/GetHudBadges` |
| Legacy | `_SyncLegacyViews` 仅保留 `members` 给场景，直到 PracticeRoom 改读 `GetIdols()` |

### 3.3 每步检查

1. 抽文件 → Facade 改委托  
2. `lua_lsp` Error=0  
3. 跑相关 smoke（至少 `_m2`/`_m5`/`_m6` 语义）  
4. MCP `build`

---

## 4. P2 — UI 拆分

### 4.1 从 M2Pages 切开

| 新文件 | 迁出函数 |
|--------|----------|
| `UI/Shared.lua` | FormatNumber/Chip/Hero/Cta/Ghost/SectionLead/ProgressRow/UI_Footer/EqualParts… |
| `UI/GroupsPage.lua` | BuildGroups + Create/Release Wizard + ShowSchedule + Summary + IdolProfile |
| `UI/ProducePage.lua` | BuildProduce + ProduceWizard |
| `UI/RecruitPage.lua` | BuildRecruit |
| `UI/RankPage.lua` | BuildRank |
| `UI/ReportPage.lua` | BuildReport |
| `UI/RoomsPanel.lua` | GetRoomTabs/Actions/BuildRoomActionGrid/OpenPracticeAssign |
| `UI/M2Pages.lua` | **仅 re-export**，保证 `require("IdolCompany.UI.M2Pages")` 不破 |

### 4.2 main 瘦身

- 迁 `BuildCharacterPage` → `UI/CharacterPage.lua`
- 迁 `SetupOnlineSession` → `Net/OnlineBootstrap.lua`（可与 P3 合并）
- 目标：`main.lua` 只含 Start/Stop/Update/Render/BuildUI 壳

---

## 5. P3 / P4（后置）

- **P3**：`Persistence/`、`Net/` 物理归位；Protocol 与 Gateway 共享 `Commands.lua`
- **P4**：`CharacterDrawing` 按部件拆；练习室输入 `PracticeRoomController`

---

## 6. 风险与回滚

| 风险 | 缓解 |
|------|------|
| 拆 Service 时闭包/self 丢失 | 统一 `Service.fn(sim, …)`，禁止隐式全局 |
| UI 拆文件漏 re-export | 过渡期 `M2Pages` 全量转发 |
| 误删仍用旧字段的场景同步 | P0 保留 `_SyncLegacyViews.members` |
| 文档误导 | implementation-guide 顶部作废声明 |

回滚：git 按阶段提交；每阶段独立可还原。

---

## 7. 本轮执行记录

- [x] 清单落盘  
- [x] P0.2 文档横幅（implementation-guide 过时声明）  
- [x] P0.3 归档 Simulation → `_archive/Simulation.legacy.lua`  
- [x] P0.4–P0.5 main 清旧栈（~2044 → ~1093）  
- [x] P0.7 / P1 build 通过  
- [x] P1a–d Domain 拆分：`Shared` + Company/Recruit/Group/Practice/Staff/Production/SongLibrary/Release/Promotion/Ranking  
- [x] Facade 瘦身：~2432 → ~759（薄委托 + Tick 编排 + 只读/Legacy）  
- [x] P2a M2Pages 拆页：Shared + Groups/Produce/Recruit/Rank/Report/Rooms（聚合 re-export）  
- [x] P2b CharacterPage 迁出；main ~946 行；Groups Wizard → GroupWizards.lua  
- [x] P3 Persistence/ + Net/ 归位（旧路径保留 compatibility shim）  
- [x] 收缩 `_SyncLegacyViews`；场景改 `GetIdols()`；榜单/服读 `state`  
- [x] P4 CharacterDrawing → Drawing/{Common,Face,Body} + 薄 facade  
- [ ] 根目录 shim 可在确认无外部依赖后删除（当前保留兼容）  

---

*维护：每完成一个勾选项，更新本节与 system-spec「实际路径」备注。*
