--[[
  CharacterDrawing — blocky idol renderer (facade)
  实现：Drawing/Common.lua, Drawing/Face.lua, Drawing/Body.lua
]]

local Common = require("IdolCompany.Drawing.Common")
local Face = require("IdolCompany.Drawing.Face")
local Body = require("IdolCompany.Drawing.Body")

local CharacterDrawing = {}

local COLORS = Common.COLORS
local Color = Common.Color
local FillRect = Common.FillRect
local Text = Common.Text
local DrawBlockBody = Body.DrawBlockBody
local DrawBackHair = Face.DrawBackHair
local DrawBlockFace = Face.DrawBlockFace

CharacterDrawing.FillRect = FillRect
CharacterDrawing.Text = Text
CharacterDrawing.DrawBlockBody = DrawBlockBody

function CharacterDrawing.DrawCharacter(ctx, config, x, baseY, scale, pose, skinColor, elapsed, liftAmount, visual)
    visual = visual or {}
    local lift = liftAmount or 0
    local liftPixels = (visual.liftPixels or 0) + 28 * lift
    local scaleX = visual.scaleX or (1 + 0.05 * lift)
    local scaleY = visual.scaleY or (1 + 0.05 * lift)
    local rotation = visual.rotation or (math.sin((elapsed or 0) * 5.0) * 0.035 * lift)
    nvgSave(ctx)
    nvgTranslate(ctx, 0, -liftPixels)
    nvgTranslate(ctx, x, baseY)
    nvgRotate(ctx, rotation)
    nvgScale(ctx, scaleX, scaleY)
    nvgTranslate(ctx, -x, -baseY)
    DrawBlockBody(ctx, config, x, baseY, scale, skinColor, pose)
    nvgRestore(ctx)
end

function CharacterDrawing.DrawAvatar(ctx, config, centerX, centerY, diameter, maskColor, maskPadding, skinColor, pose)
    local radius = diameter * 0.5
    local scale = diameter / 215
    local headWidth = 132 * scale
    local headHeight = 124 * scale
    local headY = centerY - diameter * 0.20
    local background = { 255, 229, 239, 255 }
    local outside = maskColor or { 255, 248, 251, 255 }
    maskPadding = maskPadding or 2
    local borderWidth = math.max(2, diameter * 0.035)
    local contentRadius = radius - borderWidth + 0.5

    nvgSave(ctx)
    nvgIntersectScissor(ctx, centerX - radius, centerY - radius, diameter, diameter)
    nvgBeginPath(ctx)
    nvgCircle(ctx, centerX, centerY, radius)
    nvgFillColor(ctx, Color(background))
    nvgFill(ctx)
    DrawBackHair(ctx, config, centerX - headWidth * 0.5, headY, headWidth, headHeight)
    DrawBlockFace(ctx, config, centerX, headY, headWidth, headHeight, skinColor, pose)
    nvgRestore(ctx)

    nvgSave(ctx)
    nvgShapeAntiAlias(ctx, 0)
    nvgBeginPath(ctx)
    nvgRect(ctx, centerX - radius - maskPadding, centerY - radius - maskPadding,
        diameter + maskPadding * 2, diameter + maskPadding * 2)
    nvgCircle(ctx, centerX, centerY, contentRadius)
    nvgPathWinding(ctx, NVG_HOLE)
    nvgFillColor(ctx, Color(outside))
    nvgFill(ctx)
    nvgShapeAntiAlias(ctx, 1)
    nvgBeginPath(ctx)
    nvgCircle(ctx, centerX, centerY, radius - borderWidth * 0.5)
    nvgStrokeColor(ctx, Color({ 255, 255, 255, 255 }))
    nvgStrokeWidth(ctx, borderWidth)
    nvgStroke(ctx)
    nvgRestore(ctx)
end

return CharacterDrawing
