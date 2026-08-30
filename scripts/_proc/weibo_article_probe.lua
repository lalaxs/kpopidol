-- _proc/weibo_article_probe.lua — 打印营销号热搜正文（ComposeReleaseArticle / SongBody 等
-- 拼装链路的端到端产物），供人工核对文案观感。
-- 运行：<项目根>/.cli/UrhoXRuntime _proc/weibo_article_probe.lua -tapcode_dir=<项目根> -tool_mode
function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local WeiboService = require("IdolCompany.Domain.WeiboService")
        local Schema = require("IdolCompany.Data.Schema")

        -- 曲风/主题/情绪/编制组合样例（覆盖白名单内外、无 axes 回退等路径）
        local combos = {
            { genre = "pop", theme = "first_love", mood = "sweet", texture = "synth", quality = 84 },
            { genre = "dance", theme = "youth", mood = "fiery", texture = "heavy_drums", quality = 66 },
            { genre = "ballad", theme = "rainy_night", mood = "melancholy", texture = "piano", quality = 58 },
            { genre = "rnb", theme = "city", mood = "lonely", texture = "synth", quality = 80 },
            { genre = "rock", theme = "dream", mood = "epic", texture = "guitar", quality = 72 },
            { genre = "disco", theme = "summer", mood = "playful", texture = "synth", quality = 62 },
        }

        for i, combo in ipairs(combos) do
            local sim = SimulationFacade.New()
            sim:BootstrapNewGame({})
            local okGroup, gmsg = sim:DebugEnsureGroup({})
            assert(okGroup, "DebugEnsureGroup: " .. tostring(gmsg))
            local group = sim:GetGroups()[1]
            local idols = sim:GetIdols()

            local song = Schema.CreateSong({ title = "ProbeSong" .. i })
            song.quality = combo.quality
            song.axes = {
                genreId = combo.genre, themeId = combo.theme,
                moodId = combo.mood, textureId = combo.texture,
            }
            sim.state.songs[song.id] = song

            local okPlan, pmsg = sim:CreateReleasePlan({
                groupId = group.id, type = "single", title = "ProbeAlbum" .. i,
                windowDays = 7, titleSongId = song.id, bsideSongIds = {},
            })
            assert(okPlan, "CreateReleasePlan: " .. tostring(pmsg))
            local release = sim:GetActiveRelease(group.id)
            sim:DebugAddPrep({ amount = 100 })
            local okPub, pubMsg = sim:PublishRelease({ releaseId = release.id })
            assert(okPub, "PublishRelease: " .. tostring(pubMsg))

            -- 个人趋势：好/坏各来一条（直接推进环境趋势两次，跨 24h 冷却）
            WeiboService.AdvanceAmbientTrends(sim, 8)
            sim.state.now = sim.state.now + 24 * 3600
            for _, idol in ipairs(idols) do
                idol.condition = idol.condition or {}
                idol.condition.stamina = 10
            end
            WeiboService.AdvanceAmbientTrends(sim, 8)

            print(string.format("\n########## 样例 %d：%s/%s/%s/%s q=%d ##########",
                i, combo.genre, combo.theme, combo.mood, combo.texture, combo.quality))
            for _, item in ipairs(WeiboService.GetHotSearch(sim)) do
                print(string.format("\n【%s】heat=%s tone=%s detailLen=%s",
                    item.text, tostring(item.heat), tostring(item.tone),
                    tostring(#tostring(item.detail or ""))))
                print("DETAIL>>" .. tostring(item.detail or "(nil)") .. "<<")
            end
        end
        print("\n===== END =====")
    end)
    if not ok then
        print("[weibo_article_probe] FAIL: " .. tostring(err))
    end
    engine:Exit()
end
