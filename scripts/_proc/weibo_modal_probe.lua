-- 探针：真实构建微博详情弹窗，统计实际渲染的评论行数
--  路径 A：本地直接生成微博 → 打开详情弹窗
--  路径 B：ExportSaveData → ImportSaveData（模拟多人客户端收快照）→ 打开详情弹窗
function Start()
    local ok, err = pcall(function()
        local UI = require("urhox-libs/UI")
        local LumenTheme = require("IdolCompany.UI.LumenTheme")
        local M2Pages = require("IdolCompany.UI.M2Pages")
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local WeiboService = require("IdolCompany.Domain.WeiboService")
        local Time = require("IdolCompany.Core.Time")

        local themeDef = LumenTheme.Create(UI)
        UI.Init({ theme = themeDef.theme, scale = UI.Scale.DEFAULT })
        -- 与 OpenWeiboPost 相同的高度公式
        local screenH = (UI.GetHeight and UI.GetHeight()) or 800
        local expectedBodyHeight = math.max(340, math.floor(screenH * 0.88) - 94)

        local function buildSim()
            local sim = SimulationFacade.New()
            sim:BootstrapNewGame({})
            local okGroup, groupMessage = sim:DebugEnsureGroup({})
            assert(okGroup, "debug group: " .. tostring(groupMessage))
            local group = sim:GetGroups()[1]
            group.debuted = true
            local song = {
                id = "song_probe_1", title = "探针主打", groupId = group.id,
                quality = 82, emergenceBonus = 16,
                dims = { vocal = 80, dance = 76, rap = 60, look = 84, stage = 78 },
                state = "done",
            }
            sim.state.songs[song.id] = song
            local release = {
                id = "rel_weibo_probe", kind = "comeback", title = "探针专辑",
                groupId = group.id, state = "published",
                windowDays = 3, publishedAt = sim.state.now,
                windowEndsAt = sim.state.now + 3 * Time.DAY,
                prep = { vocal = 72, dance = 66 }, parts = {},
                titleSongId = song.id,
            }
            for _, idolId in ipairs(group.memberIds) do
                release.parts[idolId] = math.floor(100 / #group.memberIds)
            end
            sim.state.releases[release.id] = release
            release.promo = {
                sales = { units = 0, revenue = 0 }, comments = {}, _commentAcc = 0, salesMul = 1,
                stage = { sessions = 0, heat = 0, fanGain = 0, numberOnes = 0 },
            }
            local post = WeiboService.OnReleasePublished(sim, release)
            assert(post, "OnReleasePublished 应生成微博")
            return sim, post
        end

        -- 统计弹窗内容树里的 Label 文本（识别评论行）
        local function collectTexts(widget, out)
            out = out or {}
            if not widget then return out end
            local text = widget.props and widget.props.text
            if type(text) == "string" then table.insert(out, text) end
            for _, child in ipairs(widget.children or {}) do
                collectTexts(child, out)
            end
            if widget.contentContainer_ then collectTexts(widget.contentContainer_, out) end
            return out
        end

        local function openAndCount(sim, post, tag)
            local modalConfig = nil
            local ctx = {
                UI = UI,
                COLORS = themeDef.colors,
                PANEL_SHADOW = themeDef.panelShadow,
                simulation = sim,
                OpenModal = function(config) modalConfig = config end,
                SetNotice = function(text) print("[notice] " .. tostring(text)) end,
            }
            M2Pages.OpenWeiboPost(ctx, post.id)
            assert(modalConfig and modalConfig.body, "应打开微博详情弹窗")
            local bodyResult = modalConfig.body()
            assert(bodyResult, "body 应返回内容")
            -- 结构校验：固定高度容器 + 末尾可收缩滚动区（评论区）
            assert(bodyResult.props and bodyResult.props.height == expectedBodyHeight,
                "body 应为固定高度容器，实际 height=" .. tostring(bodyResult.props and bodyResult.props.height))
            local scroll = bodyResult.children[#bodyResult.children]
            assert(scroll and scroll.props and scroll.props.scrollY and scroll.props.flexShrink == 1
                and scroll.props.flexBasis == 0 and scroll.props.flexGrow == 1,
                "最后一个子元素应为可收缩滚动的评论区 ScrollView")
            local texts = collectTexts(bodyResult)
            -- 评论行特征：正文里出现的评论原文（帖子 comments 的 text）
            local comments = post.comments or {}
            local shownRows = 0
            for _, c in ipairs(comments) do
                for _, t in ipairs(texts) do
                    if t == tostring(c.text) then
                        shownRows = shownRows + 1
                        break
                    end
                end
            end
            print(string.format("[PROBE][%s] post.comments=%d 弹窗实际渲染评论行=%d 文本节点=%d",
                tag, #comments, shownRows, #texts))
        end

        -- 路径 A：本地直接打开
        local simA, postA = buildSim()
        print("[PROBE][A] 初始评论数=" .. #postA.comments)
        openAndCount(simA, postA, "A本地")

        -- 路径 B：导出 → 导入（多人客户端快照路径）
        local stateCopy = simA:ExportSaveData()
        local simB = SimulationFacade.New()
        simB:BootstrapNewGame({})
        local okImport = simB:ImportSaveData(stateCopy)
        assert(okImport, "ImportSaveData 应成功")
        local importedPost = nil
        for _, p in ipairs(simB:GetWeiboPosts()) do
            if p.id == postA.id then importedPost = p break end
        end
        assert(importedPost, "导入后应找到微博")
        print("[PROBE][B] 导入后评论数=" .. #(importedPost.comments or {}))
        openAndCount(simB, importedPost, "B快照")

        print("[PROBE] ALL DONE")
    end)
    if not ok then print("[PROBE][ERROR] " .. tostring(err)) end
    engine:Exit()
end
