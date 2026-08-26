-- 拆分自 Data/Catalogs.lua：装修数据域（经 Catalogs 聚合导出）
local Catalogs = {}

-- ===== 房间装修系统 =====
-- 三类装饰层：backdrop=背景上的物品 / wall=墙面上的物品 / floor=贴墙落地的物品
-- 房间装修四大可布局区域：
--   1. wallpaper  墙纸（铺满墙面，替换式，一次一种）
--   2. floor      地面（铺满地板，替换式，一次一种）
--   3. wall       墙面摆设（墙上自由摆放，互相不重叠）
--   4. floor_item 地面摆设（地板靠墙带内自由摆放，互相不重叠）
-- 墙与地面区域之间互不检测重叠。
Catalogs.DECOR_ZONES = {
    { id = "wallpaper", label = "墙纸" },
    { id = "floor", label = "地面" },
    { id = "wall", label = "墙面摆设" },
    { id = "floor_item", label = "地面摆设" },
}

Catalogs.DECOR_ZONE_LABEL = {
    wallpaper = "墙纸",
    floor = "地面",
    wall = "墙面摆设",
    floor_item = "地面摆设",
}

-- 自由摆放物品的默认尺寸（相对屏幕宽的比例），墙纸/地面为整面铺贴不参与。
function Catalogs.DecorZone(id)
    for _, zone in ipairs(Catalogs.DECOR_ZONES) do
        if zone.id == id then return zone end
    end
    return nil
end

function Catalogs.DecorZones()
    return Catalogs.DECOR_ZONES
end

-- 装饰物品目录：asset 对应 assets/image/decor/<id>.png；aspect=宽/高。
-- zone 决定物品归属区域（见上方四类）；wall/floor_item 用 size（相对屏宽）自由摆放。
-- bonus.kind：train=练习室训练 / teach=教学室教学 / recover=休息室恢复 /
-- quality=制作室录音品质 / inspiration=办公室灵感；每件装饰仅可在 roomFit 对应房间购买和布置。
Catalogs.DECOR_ITEMS = {
    -- 墙纸：铺满墙面，替换式
    { id = "wallpaper_night", label = "星夜墙纸", zone = "wallpaper", roomFit = "practice", bonus = { kind = "train", pct = 0.05 }, price = 700 },
    { id = "wallpaper_pink", label = "樱花墙纸", zone = "wallpaper", roomFit = "lounge", bonus = { kind = "recover", pct = 0.05 }, price = 700 },
    { id = "wallpaper_wood", label = "木纹墙纸", zone = "wallpaper", roomFit = "office", bonus = { kind = "inspiration", rate = 0.6 }, price = 800 },
    { id = "wallpaper_neon", label = "霓虹墙纸", zone = "wallpaper", roomFit = "studio", bonus = { kind = "quality", pct = 0.05 }, price = 800 },
    { id = "wallpaper_chalk", label = "粉笔课堂墙纸", zone = "wallpaper", roomFit = "classroom", bonus = { kind = "teach", pct = 0.05 }, price = 700 },
    { id = "wallpaper_office_grid", label = "企划网格墙纸", zone = "wallpaper", roomFit = "office", bonus = { kind = "inspiration", rate = 0.7 }, price = 900 },
    { id = "wallpaper_practice_stripe", label = "节拍条纹墙纸", zone = "wallpaper", roomFit = "practice", bonus = { kind = "train", pct = 0.06 }, price = 900 },
    { id = "wallpaper_studio_wave", label = "声波暗纹墙纸", zone = "wallpaper", roomFit = "studio", bonus = { kind = "quality", pct = 0.06 }, price = 950 },
    { id = "wallpaper_classroom_note", label = "课程便签墙纸", zone = "wallpaper", roomFit = "classroom", bonus = { kind = "teach", pct = 0.06 }, price = 850 },
    { id = "wallpaper_lounge_cloud", label = "云朵午后墙纸", zone = "wallpaper", roomFit = "lounge", bonus = { kind = "recover", pct = 0.06 }, price = 900 },
    { id = "wallpaper_linen", label = "亚麻暖墙纸", zone = "wallpaper", roomFit = "office", bonus = { kind = "inspiration", rate = 0.6 }, price = 800 },
    { id = "wallpaper_ivory_panel", label = "象牙拼板墙纸", zone = "wallpaper", roomFit = "office", bonus = { kind = "inspiration", rate = 0.7 }, price = 900 },
    { id = "wallpaper_skyband", label = "晨空墙纸", zone = "wallpaper", roomFit = "practice", bonus = { kind = "train", pct = 0.06 }, price = 900 },
    { id = "wallpaper_carbon", label = "炭黑墙纸", zone = "wallpaper", roomFit = "studio", bonus = { kind = "quality", pct = 0.06 }, price = 950 },
    { id = "wallpaper_cream_board", label = "米白课堂墙纸", zone = "wallpaper", roomFit = "classroom", bonus = { kind = "teach", pct = 0.06 }, price = 850 },
    { id = "wallpaper_peach", label = "蜜桃墙纸", zone = "wallpaper", roomFit = "lounge", bonus = { kind = "recover", pct = 0.06 }, price = 850 },
    -- 地面：铺满地板，替换式
    { id = "floor_wood", label = "木地板", zone = "floor", roomFit = "office", bonus = { kind = "inspiration", rate = 0.5 }, price = 800 },
    { id = "floor_stage", label = "舞台地胶", zone = "floor", roomFit = "practice", bonus = { kind = "train", pct = 0.05 }, price = 800 },
    { id = "floor_marble", label = "大理石地砖", zone = "floor", roomFit = "studio", bonus = { kind = "quality", pct = 0.05 }, price = 900 },
    { id = "floor_carpet", label = "粉灰地毯", zone = "floor", roomFit = "lounge", bonus = { kind = "recover", pct = 0.05 }, price = 800 },
    { id = "floor_checker", label = "方格地砖", zone = "floor", roomFit = "classroom", bonus = { kind = "teach", pct = 0.05 }, price = 750 },
    { id = "floor_office_tile", label = "企划拼色地砖", zone = "floor", roomFit = "office", bonus = { kind = "inspiration", rate = 0.6 }, price = 900 },
    { id = "floor_practice_marks", label = "走位标记地胶", zone = "floor", roomFit = "practice", bonus = { kind = "train", pct = 0.06 }, price = 900 },
    { id = "floor_studio_cable", label = "线路导轨地面", zone = "floor", roomFit = "studio", bonus = { kind = "quality", pct = 0.06 }, price = 950 },
    { id = "floor_classroom_blocks", label = "课程色块地砖", zone = "floor", roomFit = "classroom", bonus = { kind = "teach", pct = 0.06 }, price = 850 },
    { id = "floor_lounge_rug", label = "午后拼布地毯", zone = "floor", roomFit = "lounge", bonus = { kind = "recover", pct = 0.06 }, price = 900 },
    { id = "floor_sand", label = "沙色地胶", zone = "floor", roomFit = "office", bonus = { kind = "inspiration", rate = 0.6 }, price = 850 },
    { id = "floor_spring", label = "弹性地胶", zone = "floor", roomFit = "practice", bonus = { kind = "train", pct = 0.06 }, price = 850 },
    { id = "floor_dark_oak", label = "抛光水泥地", zone = "floor", roomFit = "studio", bonus = { kind = "quality", pct = 0.06 }, price = 950 },
    { id = "floor_softmat", label = "软质地垫", zone = "floor", roomFit = "classroom", bonus = { kind = "teach", pct = 0.06 }, price = 800 },
    { id = "floor_cloud_rug", label = "雾蓝绒毯", zone = "floor", roomFit = "lounge", bonus = { kind = "recover", pct = 0.06 }, price = 850 },
    { id = "floor_arena", label = "竞技舞台地胶", zone = "floor", roomFit = "practice", bonus = { kind = "train", pct = 0.07 }, price = 1000 },
    -- 墙面摆设：墙上自由摆放
    { id = "poster_lumen", label = "LUMEN 海报", zone = "wall", size = 0.24, aspect = 0.80, roomFit = "practice", bonus = { kind = "train", pct = 0.06 }, price = 800 },
    { id = "board_cork", label = "公告软木板", zone = "wall", size = 0.21, aspect = 1.36, roomFit = "office", bonus = { kind = "inspiration", rate = 0.6 }, price = 500 },
    { id = "cube_headphones", label = "监听耳机格", zone = "wall", size = 0.12, aspect = 0.92, roomFit = "studio", bonus = { kind = "quality", pct = 0.06 }, price = 600 },
    { id = "cube_keyboard", label = "合成器格", zone = "wall", size = 0.14, aspect = 1.39, roomFit = "studio", bonus = { kind = "quality", pct = 0.04 }, price = 500 },
    { id = "cube_music", label = "音符格", zone = "wall", size = 0.12, aspect = 0.98, roomFit = "practice", bonus = { kind = "train", pct = 0.04 }, price = 500 },
    { id = "cube_trophy", label = "奖杯格", zone = "wall", size = 0.12, aspect = 1.26, roomFit = "classroom", bonus = { kind = "teach", pct = 0.05 }, price = 550 },
    { id = "cube_score", label = "乐谱格", zone = "wall", size = 0.12, aspect = 0.97, roomFit = "classroom", bonus = { kind = "teach", pct = 0.04 }, price = 450 },
    { id = "cube_camera", label = "相机格", zone = "wall", size = 0.11, aspect = 0.95, roomFit = "studio", bonus = { kind = "quality", pct = 0.04 }, price = 500 },
    { id = "cube_micstand", label = "麦克风架格", zone = "wall", size = 0.11, aspect = 1.12, roomFit = "lounge", bonus = { kind = "recover", pct = 0.05 }, price = 500 },
    { id = "cube_camcorder", label = "摄像机格", zone = "wall", size = 0.13, aspect = 1.31, roomFit = "studio", bonus = { kind = "quality", pct = 0.04 }, price = 500 },
    { id = "cube_lightstick", label = "应援灯展示格", zone = "wall", size = 0.12, aspect = 0.95, roomFit = "practice", bonus = { kind = "train", pct = 0.04 }, price = 550 },
    { id = "cube_album", label = "签名专辑陈列格", zone = "wall", size = 0.12, aspect = 1.00, roomFit = "studio", bonus = { kind = "quality", pct = 0.04 }, price = 600 },
    { id = "board_comeback", label = "回归行程板", zone = "wall", size = 0.24, aspect = 1.42, roomFit = "office", bonus = { kind = "inspiration", rate = 0.7 }, price = 700 },
    { id = "gold_record", label = "金唱片荣誉墙饰", zone = "wall", size = 0.15, aspect = 1.00, roomFit = "office", bonus = { kind = "inspiration", rate = 0.7 }, price = 850 },
    { id = "mirror_practice", label = "舞蹈练习镜", zone = "wall", size = 0.29, aspect = 0.68, roomFit = "practice", bonus = { kind = "train", pct = 0.06 }, price = 900 },
    { id = "poster_campaign_grid", label = "回归视觉海报墙", zone = "wall", size = 0.28, aspect = 1.38, roomFit = "office", bonus = { kind = "inspiration", rate = 0.7 }, price = 750 },
    { id = "wall_award_ribbons", label = "奖项缎带墙饰", zone = "wall", size = 0.25, aspect = 1.55, roomFit = "office", bonus = { kind = "inspiration", rate = 0.6 }, price = 680 },
    { id = "poster_choreo_blocks", label = "编舞分镜海报", zone = "wall", size = 0.24, aspect = 0.78, roomFit = "practice", bonus = { kind = "train", pct = 0.06 }, price = 880 },
    { id = "wall_stage_countdown", label = "舞台倒计时牌", zone = "wall", size = 0.18, aspect = 1.95, roomFit = "practice", bonus = { kind = "train", pct = 0.04 }, price = 580 },
    { id = "art_waveform_triptych", label = "波形三联画", zone = "wall", size = 0.23, aspect = 2.35, roomFit = "studio", bonus = { kind = "quality", pct = 0.05 }, price = 720 },
    { id = "wall_acoustic_tiles", label = "吸音模块拼贴墙饰", zone = "wall", size = 0.24, aspect = 1.72, roomFit = "studio", bonus = { kind = "quality", pct = 0.06 }, price = 900 },
    { id = "poster_skill_constellation", label = "能力徽章组", zone = "wall", size = 0.20, aspect = 1.32, roomFit = "classroom", bonus = { kind = "teach", pct = 0.05 }, price = 620 },
    { id = "art_sunroom_window", label = "晨光窗景插画", zone = "wall", size = 0.23, aspect = 0.86, roomFit = "lounge", bonus = { kind = "recover", pct = 0.06 }, price = 850 },
    { id = "wall_release_timeline", label = "回归节点时间轴", zone = "wall", size = 0.31, aspect = 2.10, roomFit = "office", bonus = { kind = "inspiration", rate = 0.8 }, price = 820 },
    { id = "wall_move_arrow_grid", label = "走位箭头贴纸", zone = "wall", size = 0.24, aspect = 1.65, roomFit = "practice", bonus = { kind = "train", pct = 0.05 }, price = 720 },
    { id = "wall_patch_cable_routes", label = "模块跳线贴图", zone = "wall", size = 0.23, aspect = 1.70, roomFit = "studio", bonus = { kind = "quality", pct = 0.05 }, price = 780 },
    { id = "wall_curriculum_tiles", label = "课程模块磁贴", zone = "wall", size = 0.22, aspect = 1.48, roomFit = "classroom", bonus = { kind = "teach", pct = 0.05 }, price = 690 },
    { id = "wall_mood_photo_strip", label = "心情照片贴条", zone = "wall", size = 0.23, aspect = 1.82, roomFit = "lounge", bonus = { kind = "recover", pct = 0.05 }, price = 740 },
    { id = "wall_org_flow", label = "团队协作流程贴", zone = "wall", size = 0.25, aspect = 2.05, roomFit = "office", bonus = { kind = "inspiration", rate = 0.8 }, price = 840 },
    { id = "wall_gesture_sequence", label = "手势编舞序列贴", zone = "wall", size = 0.23, aspect = 1.72, roomFit = "practice", bonus = { kind = "train", pct = 0.05 }, price = 720 },
    { id = "wall_eq_knob_stickers", label = "均衡旋钮贴纸组", zone = "wall", size = 0.24, aspect = 1.80, roomFit = "studio", bonus = { kind = "quality", pct = 0.05 }, price = 760 },
    { id = "wall_story_arc", label = "歌词故事弧线贴", zone = "wall", size = 0.24, aspect = 1.95, roomFit = "classroom", bonus = { kind = "teach", pct = 0.05 }, price = 730 },
    { id = "wall_cloud_mobile", label = "窗边枝叶墙饰", zone = "wall", size = 0.22, aspect = 1.42, roomFit = "lounge", bonus = { kind = "recover", pct = 0.05 }, price = 690 },
    { id = "wall_certificates", label = "荣誉证书框", zone = "wall", size = 0.16, aspect = 1.28, roomFit = "office", bonus = { kind = "inspiration", rate = 0.6 }, price = 600 },
    { id = "wall_whiteboard", label = "会议白板", zone = "wall", size = 0.22, aspect = 1.45, roomFit = "office", bonus = { kind = "inspiration", rate = 0.7 }, price = 750 },
    { id = "wall_trophy_row", label = "奖杯陈列架", zone = "wall", size = 0.26, aspect = 1.75, roomFit = "practice", bonus = { kind = "train", pct = 0.05 }, price = 700 },
    { id = "wall_mirror_panel", label = "条形镜面", zone = "wall", size = 0.16, aspect = 1.60, roomFit = "practice", bonus = { kind = "train", pct = 0.05 }, price = 750 },
    { id = "wall_foam_panel", label = "吸音棉墙块", zone = "wall", size = 0.20, aspect = 1.60, roomFit = "studio", bonus = { kind = "quality", pct = 0.06 }, price = 850 },
    { id = "wall_gold_disk", label = "金碟荣誉墙饰", zone = "wall", size = 0.15, aspect = 1.00, roomFit = "studio", bonus = { kind = "quality", pct = 0.05 }, price = 720 },
    { id = "wall_blackboard_mini", label = "教室小黑板", zone = "wall", size = 0.22, aspect = 1.55, roomFit = "classroom", bonus = { kind = "teach", pct = 0.06 }, price = 800 },
    { id = "wall_honor_board", label = "班级荣誉榜", zone = "wall", size = 0.20, aspect = 1.40, roomFit = "classroom", bonus = { kind = "teach", pct = 0.05 }, price = 650 },
    { id = "wall_hanging_plant", label = "吊兰挂饰", zone = "wall", size = 0.14, aspect = 1.05, roomFit = "lounge", bonus = { kind = "recover", pct = 0.05 }, price = 680 },
    { id = "wall_wall_clock", label = "圆形挂钟", zone = "wall", size = 0.14, aspect = 1.00, roomFit = "lounge", bonus = { kind = "recover", pct = 0.05 }, price = 650 },
    { id = "mic_hand", label = "手持麦克风", zone = "wall", size = 0.07, aspect = 0.45, roomFit = "practice", bonus = { kind = "train", pct = 0.03 }, price = 300 },
    -- 地面摆设：地板靠墙带内自由摆放
    { id = "floor_set", label = "音响控制台", zone = "floor_item", size = 0.20, aspect = 1.07, roomFit = "office", bonus = { kind = "inspiration", rate = 0.8 }, price = 900 },
    { id = "floor_plant", label = "观叶绿植", zone = "floor_item", size = 0.16, aspect = 0.81, roomFit = "lounge", bonus = { kind = "recover", pct = 0.06 }, price = 700 },
    { id = "floor_speakers", label = "双层监听音箱柜", zone = "floor_item", size = 0.19, aspect = 1.20, roomFit = "studio", bonus = { kind = "quality", pct = 0.07 }, price = 1050 },
    { id = "floor_refresh", label = "练习室水吧推车", zone = "floor_item", size = 0.16, aspect = 1.15, roomFit = "practice", bonus = { kind = "train", pct = 0.05 }, price = 750 },
    { id = "floor_sofa", label = "粉色懒人沙发", zone = "floor_item", size = 0.25, aspect = 1.35, roomFit = "lounge", bonus = { kind = "recover", pct = 0.08 }, price = 1100 },
    { id = "floor_songcart", label = "创作灵感推车", zone = "floor_item", size = 0.18, aspect = 1.10, roomFit = "office", bonus = { kind = "inspiration", rate = 0.9 }, price = 950 },
    { id = "floor_scorestand", label = "课堂和声谱架", zone = "floor_item", size = 0.13, aspect = 0.65, roomFit = "classroom", bonus = { kind = "teach", pct = 0.06 }, price = 800 },
    { id = "floor_planning_desk", label = "企划作战桌", zone = "floor_item", size = 0.24, aspect = 1.48, roomFit = "office", bonus = { kind = "inspiration", rate = 0.9 }, price = 1080 },
    { id = "floor_ballet_barre", label = "双杆把杆", zone = "floor_item", size = 0.29, aspect = 2.45, roomFit = "practice", bonus = { kind = "train", pct = 0.06 }, price = 950 },
    { id = "floor_mix_console", label = "多轨混音台", zone = "floor_item", size = 0.27, aspect = 1.62, roomFit = "studio", bonus = { kind = "quality", pct = 0.08 }, price = 1220 },
    { id = "floor_vocal_booth", label = "人声隔音舱", zone = "floor_item", size = 0.21, aspect = 0.82, roomFit = "studio", bonus = { kind = "quality", pct = 0.07 }, price = 1100 },
    { id = "floor_workshop_table", label = "小组教学工作台", zone = "floor_item", size = 0.26, aspect = 1.36, roomFit = "classroom", bonus = { kind = "teach", pct = 0.07 }, price = 1020 },
    { id = "floor_reading_nook", label = "软垫阅读角", zone = "floor_item", size = 0.25, aspect = 1.18, roomFit = "lounge", bonus = { kind = "recover", pct = 0.08 }, price = 1160 },
    { id = "floor_snack_shelf", label = "茶点零食架", zone = "floor_item", size = 0.19, aspect = 0.94, roomFit = "lounge", bonus = { kind = "recover", pct = 0.06 }, price = 880 },
    { id = "floor_briefing_stand", label = "立式简报屏", zone = "floor_item", size = 0.18, aspect = 0.92, roomFit = "office", bonus = { kind = "inspiration", rate = 1.0 }, price = 1050 },
    { id = "floor_rhythm_step_mat", label = "节拍脚位垫", zone = "floor_item", size = 0.28, aspect = 1.55, roomFit = "practice", bonus = { kind = "train", pct = 0.07 }, price = 1080 },
    { id = "floor_synth_rack", label = "模块合成器机架", zone = "floor_item", size = 0.25, aspect = 1.28, roomFit = "studio", bonus = { kind = "quality", pct = 0.08 }, price = 1240 },
    { id = "floor_demo_podium", label = "示范讲台", zone = "floor_item", size = 0.21, aspect = 1.08, roomFit = "classroom", bonus = { kind = "teach", pct = 0.07 }, price = 1020 },
    { id = "floor_tea_corner", label = "暖饮茶几角", zone = "floor_item", size = 0.24, aspect = 1.20, roomFit = "lounge", bonus = { kind = "recover", pct = 0.08 }, price = 1150 },
    { id = "floor_call_station", label = "电话会议工作站", zone = "floor_item", size = 0.24, aspect = 1.34, roomFit = "office", bonus = { kind = "inspiration", rate = 1.0 }, price = 1120 },
    { id = "floor_tumble_mat_stack", label = "翻滚垫收纳组", zone = "floor_item", size = 0.27, aspect = 1.72, roomFit = "practice", bonus = { kind = "train", pct = 0.07 }, price = 1080 },
    { id = "floor_turntable_desk", label = "黑胶监听桌", zone = "floor_item", size = 0.23, aspect = 1.30, roomFit = "studio", bonus = { kind = "quality", pct = 0.07 }, price = 1100 },
    { id = "floor_tablet_tower", label = "平板充电塔", zone = "floor_item", size = 0.19, aspect = 0.74, roomFit = "classroom", bonus = { kind = "teach", pct = 0.07 }, price = 960 },
    { id = "floor_game_console_corner", label = "双人游戏机角", zone = "floor_item", size = 0.24, aspect = 1.38, roomFit = "lounge", bonus = { kind = "recover", pct = 0.08 }, price = 1160 },
    { id = "floor_file_cabinet", label = "文件柜", zone = "floor_item", size = 0.12, aspect = 0.90, roomFit = "office", bonus = { kind = "inspiration", rate = 0.8 }, price = 850 },
    { id = "floor_office_chair", label = "办公椅", zone = "floor_item", size = 0.14, aspect = 1.10, roomFit = "office", bonus = { kind = "inspiration", rate = 0.6 }, price = 600 },
    { id = "floor_foam_rack", label = "泡沫轴架", zone = "floor_item", size = 0.22, aspect = 1.50, roomFit = "practice", bonus = { kind = "train", pct = 0.06 }, price = 850 },
    { id = "floor_piano_keyboard", label = "电钢琴", zone = "floor_item", size = 0.24, aspect = 2.00, roomFit = "studio", bonus = { kind = "quality", pct = 0.08 }, price = 1150 },
    { id = "floor_mic_boom", label = "话筒吊臂", zone = "floor_item", size = 0.10, aspect = 1.15, roomFit = "studio", bonus = { kind = "quality", pct = 0.06 }, price = 900 },
    { id = "floor_podium_desk", label = "讲台", zone = "floor_item", size = 0.18, aspect = 1.15, roomFit = "classroom", bonus = { kind = "teach", pct = 0.06 }, price = 900 },
    { id = "floor_armchair_solo", label = "单人休闲椅", zone = "floor_item", size = 0.16, aspect = 1.15, roomFit = "lounge", bonus = { kind = "recover", pct = 0.07 }, price = 1000 },
    { id = "floor_book_shelf", label = "书墙架", zone = "floor_item", size = 0.18, aspect = 0.95, roomFit = "lounge", bonus = { kind = "recover", pct = 0.07 }, price = 950 },
}

function Catalogs.DecorItem(id)
    for _, item in ipairs(Catalogs.DECOR_ITEMS) do
        if item.id == id then return item end
    end
    return nil
end

function Catalogs.DecorItemsByZone(zone, roomId)
    local roomFit = roomId
    if type(roomId) == "string" and roomId:find("^practice_") then roomFit = "practice" end
    if type(roomId) == "string" and roomId:find("^lounge_") then roomFit = "lounge" end
    local list = {}
    for _, item in ipairs(Catalogs.DECOR_ITEMS) do
        if item.zone == zone and (not roomFit or item.roomFit == roomFit) then
            table.insert(list, item)
        end
    end
    return list
end

return Catalogs
