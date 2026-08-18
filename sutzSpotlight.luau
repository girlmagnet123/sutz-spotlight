--!strict
--[[
	sutzSpotlight
	A self-contained, Trove-managed tutorial spotlight for screen and world targets.

	The overlay is click-through by default. Set BlockInput = true (or call
	SetInputBlocking) to intercept pointer input outside the cutout while leaving
	the cutout's bounding rectangle interactive.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Trove = require(script.Parent:WaitForChild("trove"))

export type Shape = "Circle" | "Square" | "Rounded" | "Rectangle"

export type Options = {
	Parent: Instance?,
	Name: string?,
	DisplayOrder: number?,
	ZIndex: number?,
	OverlayColor: Color3?,
	OverlayTransparency: number?,
	OutlineColor: Color3?,
	OutlineTransparency: number?,
	OutlineThickness: number?,
	TransitionTime: number?,
	FollowResponse: number?,
	Shape: Shape?,
	Padding: number | Vector2?,
	BlockInput: boolean?,
	OffscreenIndicator: boolean?,
	SafeMargin: number?,
	HintWidth: number?,
	HintOffset: number?,
	HintPlacement: string?,
	HintBackgroundColor: Color3?,
	HintTextColor: Color3?,
	HintTextSize: number?,
	PulseAmount: number?,
	PulseSpeed: number?,
	WorldHighlight: boolean?,
	HighlightColor: Color3?,
	WorldRadiusPadding: number?,
}

export type TargetOptions = {
	Padding: number | Vector2?,
	Hint: string?,
	Text: string?,
	Shape: Shape?,
	Radius: number?,
	Offset: Vector2?,
	OffsetX: number?,
	OffsetY: number?,
	OffsetYScale: number?,
	Highlight: boolean?,
	HintPlacement: string?,
	Snap: boolean?,
}

export type Step = {
	Target: (GuiObject | BasePart | Model | Attachment | Vector3)?,
	UI: GuiObject?,
	Part: (BasePart | Model | Attachment)?,
	World: Vector3?,
	Options: TargetOptions?,
	Padding: number | Vector2?,
	Text: string?,
	Hint: string?,
	Shape: Shape?,
	Radius: number?,
	Pulse: number | boolean?,
	PulseSpeed: number?,
	OnShow: ((number, Step) -> ())?,
}

local DEFAULTS: Options = table.freeze({
	Name = "SutzSpotlight",
	DisplayOrder = 1000,
	ZIndex = 100,
	OverlayColor = Color3.new(0, 0, 0),
	OverlayTransparency = 0.32,
	OutlineColor = Color3.new(1, 1, 1),
	OutlineTransparency = 0.05,
	OutlineThickness = 2,
	TransitionTime = 0.24,
	FollowResponse = 18,
	Shape = "Rounded",
	Padding = 12,
	BlockInput = false,
	OffscreenIndicator = true,
	SafeMargin = 30,
	HintWidth = 330,
	HintOffset = 18,
	HintPlacement = "Auto",
	HintBackgroundColor = Color3.fromRGB(22, 22, 26),
	HintTextColor = Color3.new(1, 1, 1),
	HintTextSize = 18,
	PulseAmount = 8,
	PulseSpeed = 2.4,
	WorldHighlight = true,
	HighlightColor = Color3.fromRGB(255, 230, 92),
	WorldRadiusPadding = 1.18,
})

local SHAPE_ALIASES = table.freeze({
	circle = "Circle",
	oval = "Circle",
	square = "Square",
	rounded = "Rounded",
	round = "Rounded",
	rectangle = "Rectangle",
	rect = "Rectangle",
})

local Spotlight = {} :: any
Spotlight.__index = Spotlight

local function cloneDefaults(options: Options?): { [string]: any }
	local result: { [string]: any } = {}
	for key, value in DEFAULTS :: any do
		result[key] = value
	end
	if options then
		for key, value in options :: any do
			if value ~= nil then
				result[key] = value
			end
		end
	end
	return result
end

local function safeSet(instance: Instance, property: string, value: any)
	pcall(function()
		(instance :: any)[property] = value
	end)
end

local function makeFrame(name: string, parent: Instance, zIndex: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.ZIndex = zIndex
	frame.Parent = parent
	return frame
end

local function normalizeShape(shape: string?): Shape
	if not shape then
		return "Rounded"
	end
	return (SHAPE_ALIASES[string.lower(shape)] or "Rounded") :: Shape
end

local function normalizePadding(value: number | Vector2?): Vector2
	if typeof(value) == "Vector2" then
		return value :: Vector2
	end
	local amount = if typeof(value) == "number" then math.max(0, value :: number) else 0
	return Vector2.new(amount, amount)
end

local function shapeSize(shape: Shape, size: Vector2): Vector2
	local x = math.max(0, size.X)
	local y = math.max(0, size.Y)
	if shape == "Circle" or shape == "Square" then
		local maximum = math.max(x, y)
		return Vector2.new(maximum, maximum)
	end
	return Vector2.new(x, y)
end

local function cornerRadius(shape: Shape): UDim
	if shape == "Circle" then
		return UDim.new(1, 0)
	elseif shape == "Square" then
		return UDim.new(0, 0)
	elseif shape == "Rectangle" then
		return UDim.new(0, 7)
	end
	return UDim.new(0, 18)
end

local function isGuiVisible(gui: GuiObject): boolean
	if not gui.Visible or gui.AbsoluteSize.X <= 0 or gui.AbsoluteSize.Y <= 0 then
		return false
	end

	local ancestor = gui.Parent
	while ancestor do
		if ancestor:IsA("GuiObject") and not ancestor.Visible then
			return false
		elseif ancestor:IsA("LayerCollector") and not ancestor.Enabled then
			return false
		end
		ancestor = ancestor.Parent
	end

	return gui:IsDescendantOf(game)
end

local function intersectsScreen(center: Vector2, size: Vector2, screen: Vector2): boolean
	local half = size * 0.5
	return center.X + half.X > 0
		and center.Y + half.Y > 0
		and center.X - half.X < screen.X
		and center.Y - half.Y < screen.Y
end

local function getInstanceBounds(instance: Instance): (CFrame?, Vector3?)
	if instance:IsA("BasePart") then
		return instance.CFrame, instance.Size
	elseif instance:IsA("Model") then
		local ok, cf, size = pcall(instance.GetBoundingBox, instance)
		if ok then
			return cf, size
		end
	end
	return nil, nil
end

local function projectBounds(camera: Camera, cf: CFrame, size: Vector3): (Vector2?, Vector2?)
	local half = size * 0.5
	local minimum = Vector2.new(math.huge, math.huge)
	local maximum = Vector2.new(-math.huge, -math.huge)
	local count = 0

	for x = -1, 1, 2 do
		for y = -1, 1, 2 do
			for z = -1, 1, 2 do
				local point = cf:PointToWorldSpace(Vector3.new(half.X * x, half.Y * y, half.Z * z))
				local projected = camera:WorldToViewportPoint(point)
				if projected.Z > 0 then
					minimum = Vector2.new(math.min(minimum.X, projected.X), math.min(minimum.Y, projected.Y))
					maximum = Vector2.new(math.max(maximum.X, projected.X), math.max(maximum.Y, projected.Y))
					count += 1
				end
			end
		end
	end

	if count == 0 then
		return nil, nil
	end
	return minimum, maximum
end

local function radiusToPixels(camera: Camera, position: Vector3, radius: number): number
	local center = camera:WorldToViewportPoint(position)
	if center.Z <= 0 then
		return 0
	end

	local right = camera:WorldToViewportPoint(position + camera.CFrame.RightVector * radius)
	local up = camera:WorldToViewportPoint(position + camera.CFrame.UpVector * radius)
	local horizontal = math.abs(right.X - center.X)
	local vertical = math.abs(up.Y - center.Y)
	return math.max(horizontal, vertical, 1)
end

local function clampPoint(point: Vector2, screen: Vector2, margin: number): Vector2
	return Vector2.new(
		math.clamp(point.X, margin, math.max(margin, screen.X - margin)),
		math.clamp(point.Y, margin, math.max(margin, screen.Y - margin))
	)
end

local function projectToEdge(point: Vector2, screen: Vector2, margin: number): (Vector2, number)
	local center = screen * 0.5
	local direction = point - center
	if direction.Magnitude < 0.001 then
		direction = Vector2.new(0, -1)
	end
	direction = direction.Unit

	local halfWidth = math.max(1, screen.X * 0.5 - margin)
	local halfHeight = math.max(1, screen.Y * 0.5 - margin)
	local xScale = if math.abs(direction.X) > 0.0001 then halfWidth / math.abs(direction.X) else math.huge
	local yScale = if math.abs(direction.Y) > 0.0001 then halfHeight / math.abs(direction.Y) else math.huge
	local distance = math.min(xScale, yScale)
	local position = center + direction * distance
	local rotation = math.deg(math.atan2(direction.Y, direction.X))
	return position, rotation
end

local function createEvent(trove: any): BindableEvent
	local event = Instance.new("BindableEvent")
	trove:Add(event)
	return event
end

function Spotlight.new(options: Options?): any
	assert(RunService:IsClient(), "sutzSpotlight.new() must be called from a client")

	local player = Players.LocalPlayer
	assert(player, "sutzSpotlight requires Players.LocalPlayer")

	local config = cloneDefaults(options)
	local parent = config.Parent
	if not parent then
		parent = player:WaitForChild("PlayerGui")
	end
	assert(typeof(parent) == "Instance", "Spotlight Parent must be an Instance")

	local rootTrove = Trove.new()
	local targetTrove = Trove.new()
	local visualTrove = Trove.new()
	rootTrove:Add(targetTrove)
	rootTrove:Add(visualTrove)

	local gui = Instance.new("ScreenGui")
	gui.Name = config.Name
	gui.DisplayOrder = config.DisplayOrder
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.Enabled = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	safeSet(gui, "ClipToDeviceSafeArea", false)
	safeSet(gui, "SafeAreaCompatibility", Enum.SafeAreaCompatibility.None)
	-- CoreUISafeInsets gives this overlay the same zero-origin coordinate space
	-- used by GuiObject.AbsolutePosition. Using None with IgnoreGuiInset shifts
	-- the root canvas upward by the top inset and misaligns every cutout.
	safeSet(gui, "ScreenInsets", Enum.ScreenInsets.CoreUISafeInsets)
	gui.Parent = parent
	rootTrove:Add(gui)

	local container = makeFrame("Container", gui, config.ZIndex)
	container.Size = UDim2.fromScale(1, 1)

	local cutout = makeFrame("Cutout", container, config.ZIndex)
	cutout.AnchorPoint = Vector2.new(0.5, 0.5)
	cutout.Position = UDim2.fromScale(0.5, 0.5)
	cutout.Size = UDim2.fromOffset(0, 0)

	local cutoutCorner = Instance.new("UICorner")
	cutoutCorner.Name = "Shape"
	cutoutCorner.CornerRadius = cornerRadius(normalizeShape(config.Shape))
	cutoutCorner.Parent = cutout

	local dimStroke = Instance.new("UIStroke")
	dimStroke.Name = "DimOutsideCutout"
	dimStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	dimStroke.Color = config.OverlayColor
	dimStroke.Thickness = 16384
	dimStroke.Transparency = 1
	dimStroke.LineJoinMode = Enum.LineJoinMode.Round
	dimStroke.Parent = cutout

	local outlineStroke = Instance.new("UIStroke")
	outlineStroke.Name = "CutoutOutline"
	outlineStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	outlineStroke.Color = config.OutlineColor
	outlineStroke.Thickness = config.OutlineThickness
	outlineStroke.Transparency = 1
	outlineStroke.LineJoinMode = Enum.LineJoinMode.Round
	outlineStroke.Parent = cutout

	local hint = Instance.new("TextLabel")
	hint.Name = "Hint"
	hint.AnchorPoint = Vector2.new(0.5, 0.5)
	hint.Size = UDim2.fromOffset(config.HintWidth, 0)
	hint.AutomaticSize = Enum.AutomaticSize.Y
	hint.BackgroundColor3 = config.HintBackgroundColor
	hint.BackgroundTransparency = 1
	hint.BorderSizePixel = 0
	hint.Font = Enum.Font.GothamBold
	hint.RichText = true
	hint.Text = ""
	hint.TextColor3 = config.HintTextColor
	hint.TextSize = config.HintTextSize
	hint.TextTransparency = 1
	hint.TextWrapped = true
	hint.ZIndex = config.ZIndex + 5
	hint.Parent = container

	local hintCorner = Instance.new("UICorner")
	hintCorner.CornerRadius = UDim.new(0, 12)
	hintCorner.Parent = hint

	local hintPadding = Instance.new("UIPadding")
	hintPadding.PaddingTop = UDim.new(0, 10)
	hintPadding.PaddingBottom = UDim.new(0, 10)
	hintPadding.PaddingLeft = UDim.new(0, 14)
	hintPadding.PaddingRight = UDim.new(0, 14)
	hintPadding.Parent = hint

	local arrow = Instance.new("TextLabel")
	arrow.Name = "OffscreenIndicator"
	arrow.AnchorPoint = Vector2.new(0.5, 0.5)
	arrow.Size = UDim2.fromOffset(42, 42)
	arrow.BackgroundColor3 = config.HintBackgroundColor
	arrow.BackgroundTransparency = 0.12
	arrow.BorderSizePixel = 0
	arrow.Font = Enum.Font.GothamBlack
	arrow.Text = "➤"
	arrow.TextColor3 = config.HighlightColor
	arrow.TextScaled = true
	arrow.Visible = false
	arrow.ZIndex = config.ZIndex + 6
	arrow.Parent = container

	local arrowCorner = Instance.new("UICorner")
	arrowCorner.CornerRadius = UDim.new(1, 0)
	arrowCorner.Parent = arrow

	local blockers = {}
	for _, name in { "Top", "Bottom", "Left", "Right" } do
		local blocker = Instance.new("TextButton")
		blocker.Name = "InputBlocker" .. name
		blocker.AutoButtonColor = false
		blocker.BackgroundTransparency = 1
		blocker.BorderSizePixel = 0
		blocker.Text = ""
		blocker.Active = true
		blocker.Selectable = false
		blocker.Visible = false
		blocker.ZIndex = config.ZIndex + 2
		blocker.Parent = container
		blockers[name] = blocker
	end

	local stepChangedEvent = createEvent(rootTrove)
	local completedEvent = createEvent(rootTrove)
	local skippedEvent = createEvent(rootTrove)
	local visibilityChangedEvent = createEvent(rootTrove)
	local targetLostEvent = createEvent(rootTrove)

	local self = setmetatable({
		_config = config,
		_trove = rootTrove,
		_targetTrove = targetTrove,
		_visualTrove = visualTrove,
		_target = nil,
		_active = false,
		_destroyed = false,
		_hintEnabled = true,
		_inputBlocking = config.BlockInput,
		_shape = normalizeShape(config.Shape),
		_padding = normalizePadding(config.Padding),
		_currentPosition = Vector2.zero,
		_currentSize = Vector2.zero,
		_targetPosition = Vector2.zero,
		_targetSize = Vector2.zero,
		_targetScreenPoint = Vector2.zero,
		_targetOnScreen = true,
		_hasLayout = false,
		_snapNext = true,
		_pulseEnabled = false,
		_pulseAmount = config.PulseAmount,
		_pulseSpeed = config.PulseSpeed,
		_pulseClock = 0,
		_highlight = nil,
		_steps = {},
		_stepIndex = 0,
		_skipReason = nil,

		gui = gui,
		container = container,
		cutout = cutout,
		hint = hint,
		arrow = arrow,

		StepChanged = stepChangedEvent.Event,
		Completed = completedEvent.Event,
		Skipped = skippedEvent.Event,
		VisibilityChanged = visibilityChangedEvent.Event,
		TargetLost = targetLostEvent.Event,

		_stepChangedEvent = stepChangedEvent,
		_completedEvent = completedEvent,
		_skippedEvent = skippedEvent,
		_visibilityChangedEvent = visibilityChangedEvent,
		_targetLostEvent = targetLostEvent,

		_dimStroke = dimStroke,
		_outlineStroke = outlineStroke,
		_cutoutCorner = cutoutCorner,
		_blockers = blockers,
	}, Spotlight)

	-- Compatibility with SpotlightUI's lower-cased signal properties.
	self.stepCompleted = self.StepChanged
	self.sequenceCompleted = self.Completed

	rootTrove:Connect(RunService.RenderStepped, function(dt: number)
		self:_render(dt)
	end)

	return self
end

function Spotlight:_assertAlive()
	assert(not self._destroyed, "Cannot use a destroyed sutzSpotlight")
end

function Spotlight:_viewportSize(): Vector2
	local size = self.container.AbsoluteSize
	if size.X > 0 and size.Y > 0 then
		return size
	end
	local camera = Workspace.CurrentCamera
	return if camera then camera.ViewportSize else Vector2.new(1920, 1080)
end

function Spotlight:_setHighlight(instance: Instance?, enabled: boolean)
	if self._highlight then
		self._highlight:Destroy()
		self._highlight = nil
	end
	if not enabled or not instance or not (instance:IsA("BasePart") or instance:IsA("Model")) then
		return
	end

	local highlight = Instance.new("Highlight")
	highlight.Name = "TutorialSpotlightHighlight"
	highlight.Adornee = instance
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.FillColor = self._config.HighlightColor
	highlight.FillTransparency = 0.9
	highlight.OutlineColor = self._config.HighlightColor
	highlight.OutlineTransparency = 0.08
	highlight.Parent = instance
	self._targetTrove:Add(highlight)
	self._highlight = highlight
end

function Spotlight:_loseTarget(instance: Instance?)
	if not self._target then
		return
	end
	local oldTarget = self._target
	self._target = nil
	self._targetTrove:Clean()
	self._highlight = nil
	self._snapNext = true
	self._targetLostEvent:Fire(instance or oldTarget.object)
end

function Spotlight:_measureGui(target: any, screen: Vector2): (Vector2, Vector2, boolean)
	local gui = target.object :: GuiObject
	if not gui.Parent then
		self:_loseTarget(gui)
		return screen * 0.5, Vector2.zero, false
	end

	-- AbsolutePosition is in global screen coordinates, while Position on the
	-- cutout is local to our container. Subtracting the live container origin
	-- handles every ScreenInsets/IgnoreGuiInset combination without guessing.
	local position = gui.AbsolutePosition - self.container.AbsolutePosition
	local size = gui.AbsoluteSize

	local offset = target.offset or Vector2.zero
	offset += Vector2.new(target.offsetX or 0, (target.offsetY or 0) + (target.offsetYScale or 0) * screen.Y)
	local center = position + size * 0.5 + offset
	local padding = target.padding
	local padded = size + padding * 2
	local shaped = shapeSize(target.shape, padded)
	local visible = isGuiVisible(gui) and intersectsScreen(center, shaped, screen)
	return center, shaped, visible
end

function Spotlight:_worldData(target: any): (Vector3?, CFrame?, Vector3?)
	local object = target.object
	if typeof(object) == "Instance" then
		if not object.Parent then
			self:_loseTarget(object)
			return nil, nil, nil
		end
		if object:IsA("Attachment") then
			return object.WorldPosition, nil, nil
		end
		local cf, size = getInstanceBounds(object)
		if cf then
			return cf.Position, cf, size
		end
		self:_loseTarget(object)
		return nil, nil, nil
	end
	return target.position, nil, nil
end

function Spotlight:_measureWorld(target: any, screen: Vector2): (Vector2, Vector2, boolean)
	local camera = Workspace.CurrentCamera
	if not camera then
		return screen * 0.5, Vector2.zero, false
	end

	local position, boundsCF, boundsSize = self:_worldData(target)
	if not position then
		return screen * 0.5, Vector2.zero, false
	end

	local projected = camera:WorldToViewportPoint(position)
	-- World projection returns screen coordinates; convert them to the same
	-- container-local space used by UI targets and layout.
	local rawPoint = Vector2.new(projected.X, projected.Y) - self.container.AbsolutePosition
	if projected.Z <= 0 then
		rawPoint = screen - rawPoint
	end
	rawPoint += target.offset or Vector2.zero

	local projectedSize: Vector2
	local minPoint, maxPoint
	if boundsCF and boundsSize and not target.radius then
		minPoint, maxPoint = projectBounds(camera, boundsCF, boundsSize)
	end

	if minPoint and maxPoint then
		projectedSize = (maxPoint - minPoint) * self._config.WorldRadiusPadding
	else
		local radius = target.radius or 4
		local pixelRadius = radiusToPixels(camera, position, radius) * self._config.WorldRadiusPadding
		projectedSize = Vector2.new(pixelRadius * 2, pixelRadius * 2)
	end

	local padding = target.padding
	projectedSize += padding * 2
	projectedSize = shapeSize(target.shape, projectedSize)
	local visible = projected.Z > 0 and intersectsScreen(rawPoint, projectedSize, screen)
	return rawPoint, projectedSize, visible
end

function Spotlight:_updateBlockers(screen: Vector2, position: Vector2, size: Vector2)
	local enabled = self._active and self._inputBlocking
	for _, blocker in self._blockers do
		blocker.Visible = enabled
	end
	if not enabled then
		return
	end

	local half = size * 0.5
	local left = math.clamp(position.X - half.X, 0, screen.X)
	local right = math.clamp(position.X + half.X, 0, screen.X)
	local top = math.clamp(position.Y - half.Y, 0, screen.Y)
	local bottom = math.clamp(position.Y + half.Y, 0, screen.Y)

	local topBlocker = self._blockers.Top
	topBlocker.Position = UDim2.fromOffset(0, 0)
	topBlocker.Size = UDim2.fromOffset(screen.X, top)

	local bottomBlocker = self._blockers.Bottom
	bottomBlocker.Position = UDim2.fromOffset(0, bottom)
	bottomBlocker.Size = UDim2.fromOffset(screen.X, math.max(0, screen.Y - bottom))

	local leftBlocker = self._blockers.Left
	leftBlocker.Position = UDim2.fromOffset(0, top)
	leftBlocker.Size = UDim2.fromOffset(left, math.max(0, bottom - top))

	local rightBlocker = self._blockers.Right
	rightBlocker.Position = UDim2.fromOffset(right, top)
	rightBlocker.Size = UDim2.fromOffset(math.max(0, screen.X - right), math.max(0, bottom - top))
end

function Spotlight:_updateHint(screen: Vector2, position: Vector2, size: Vector2)
	local textVisible = self._active and self._hintEnabled and self.hint.Text ~= ""
	self.hint.Visible = textVisible
	if not textVisible then
		return
	end

	local hintSize = self.hint.AbsoluteSize
	if hintSize.X <= 0 or hintSize.Y <= 0 then
		hintSize = Vector2.new(self._config.HintWidth, 60)
	end

	local placement = if self._target and self._target.hintPlacement then self._target.hintPlacement else self._config.HintPlacement
	placement = string.lower(placement or "auto")
	local offset = self._config.HintOffset
	local safe = self._config.SafeMargin
	local halfTarget = size * 0.5
	local halfHint = hintSize * 0.5

	local candidates = {
		bottom = Vector2.new(position.X, position.Y + halfTarget.Y + offset + halfHint.Y),
		top = Vector2.new(position.X, position.Y - halfTarget.Y - offset - halfHint.Y),
		right = Vector2.new(position.X + halfTarget.X + offset + halfHint.X, position.Y),
		left = Vector2.new(position.X - halfTarget.X - offset - halfHint.X, position.Y),
	}

	local function fits(point: Vector2): boolean
		return point.X - halfHint.X >= safe
			and point.X + halfHint.X <= screen.X - safe
			and point.Y - halfHint.Y >= safe
			and point.Y + halfHint.Y <= screen.Y - safe
	end

	local chosen = candidates[placement]
	if not chosen then
		for _, name in { "bottom", "top", "right", "left" } do
			if fits(candidates[name]) then
				chosen = candidates[name]
				break
			end
		end
	end
	chosen = chosen or candidates.bottom
	chosen = Vector2.new(
		math.clamp(chosen.X, safe + halfHint.X, math.max(safe + halfHint.X, screen.X - safe - halfHint.X)),
		math.clamp(chosen.Y, safe + halfHint.Y, math.max(safe + halfHint.Y, screen.Y - safe - halfHint.Y))
	)
	self.hint.Position = UDim2.fromOffset(chosen.X, chosen.Y)
end

function Spotlight:_updateArrow(screen: Vector2)
	local visible = self._active
		and self._config.OffscreenIndicator
		and self._target ~= nil
		and not self._targetOnScreen

	self.arrow.Visible = visible
	if not visible then
		return
	end

	local point, rotation = projectToEdge(self._targetScreenPoint, screen, self._config.SafeMargin)
	self.arrow.Position = UDim2.fromOffset(point.X, point.Y)
	self.arrow.Rotation = rotation
end

function Spotlight:_render(dt: number)
	if self._destroyed or not self._active then
		return
	end

	local screen = self:_viewportSize()
	local measuredPosition = screen * 0.5
	local measuredSize = Vector2.zero
	local onScreen = true

	if self._target then
		if self._target.kind == "Gui" then
			measuredPosition, measuredSize, onScreen = self:_measureGui(self._target, screen)
		else
			measuredPosition, measuredSize, onScreen = self:_measureWorld(self._target, screen)
		end
	end

	self._targetScreenPoint = measuredPosition
	self._targetOnScreen = onScreen
	if onScreen then
		self._targetPosition = measuredPosition
		self._targetSize = measuredSize
	else
		self._targetPosition = screen * 0.5
		self._targetSize = Vector2.zero
	end

	self._pulseClock += dt
	local pulse = 0
	if self._pulseEnabled and onScreen then
		pulse = math.sin(self._pulseClock * math.pi * 2 * self._pulseSpeed) * self._pulseAmount
	end
	local desiredSize = Vector2.new(
		math.max(0, self._targetSize.X + pulse * 2),
		math.max(0, self._targetSize.Y + pulse * 2)
	)

	if self._snapNext or not self._hasLayout then
		self._currentPosition = self._targetPosition
		self._currentSize = desiredSize
		self._snapNext = false
		self._hasLayout = true
	else
		local alpha = 1 - math.exp(-self._config.FollowResponse * math.max(0, dt))
		self._currentPosition = self._currentPosition:Lerp(self._targetPosition, alpha)
		self._currentSize = self._currentSize:Lerp(desiredSize, alpha)
	end

	self.cutout.Position = UDim2.fromOffset(self._currentPosition.X, self._currentPosition.Y)
	self.cutout.Size = UDim2.fromOffset(self._currentSize.X, self._currentSize.Y)
	self:_updateBlockers(screen, self._currentPosition, self._currentSize)
	self:_updateHint(screen, self._currentPosition, self._currentSize)
	self:_updateArrow(screen)

	if self._highlight then
		local wave = if self._pulseEnabled then (math.sin(self._pulseClock * math.pi * 2 * self._pulseSpeed) + 1) * 0.5 else 0
		self._highlight.OutlineTransparency = 0.08 + wave * 0.34
		self._highlight.Enabled = self._active
	end
end

function Spotlight:_tween(instance: Instance, properties: { [string]: any }, duration: number)
	local tween = TweenService:Create(
		instance,
		TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		properties
	)
	self._visualTrove:Add(tween, "Cancel")
	tween:Play()
	return tween
end

function Spotlight:_refreshHintFade(show: boolean, immediate: boolean?)
	local visible = show and self._hintEnabled and self.hint.Text ~= ""
	if immediate then
		self.hint.BackgroundTransparency = if visible then 0.12 else 1
		self.hint.TextTransparency = if visible then 0 else 1
		return
	end
	self:_tween(self.hint, {
		BackgroundTransparency = if visible then 0.12 else 1,
		TextTransparency = if visible then 0 else 1,
	}, self._config.TransitionTime)
end

function Spotlight:Configure(options: Options)
	self:_assertAlive()
	for key, value in options :: any do
		if value ~= nil and key ~= "Parent" then
			self._config[key] = value
		end
	end

	self._shape = normalizeShape(self._config.Shape)
	self._padding = normalizePadding(self._config.Padding)
	self._inputBlocking = self._config.BlockInput
	self._cutoutCorner.CornerRadius = cornerRadius(self._shape)
	self._dimStroke.Color = self._config.OverlayColor
	self._outlineStroke.Color = self._config.OutlineColor
	self._outlineStroke.Thickness = self._config.OutlineThickness
	self.hint.BackgroundColor3 = self._config.HintBackgroundColor
	self.hint.TextColor3 = self._config.HintTextColor
	self.hint.TextSize = self._config.HintTextSize
	self.hint.Size = UDim2.fromOffset(self._config.HintWidth, 0)
	self.arrow.BackgroundColor3 = self._config.HintBackgroundColor
	self.arrow.TextColor3 = self._config.HighlightColor
	return self
end

function Spotlight:Show()
	self:_assertAlive()
	self._visualTrove:Clean()
	self.gui.Enabled = true
	self.container.Visible = true
	self._active = true
	self._hasLayout = false
	self._snapNext = true
	if self._highlight then
		self._highlight.Enabled = true
	end

	self:_tween(self._dimStroke, { Transparency = self._config.OverlayTransparency }, self._config.TransitionTime)
	self:_tween(self._outlineStroke, { Transparency = self._config.OutlineTransparency }, self._config.TransitionTime)
	self:_refreshHintFade(true, false)
	self._visibilityChangedEvent:Fire(true)
	return self
end

function Spotlight:Hide(immediate: boolean?)
	self:_assertAlive()
	self._visualTrove:Clean()
	self._active = false
	self.arrow.Visible = false
	for _, blocker in self._blockers do
		blocker.Visible = false
	end
	if self._highlight then
		self._highlight.Enabled = false
	end

	local duration = if immediate then 0 else self._config.TransitionTime
	if immediate then
		self._dimStroke.Transparency = 1
		self._outlineStroke.Transparency = 1
		self:_refreshHintFade(false, true)
		self.gui.Enabled = false
	else
		self:_tween(self._dimStroke, { Transparency = 1 }, duration)
		self:_tween(self._outlineStroke, { Transparency = 1 }, duration)
		self:_refreshHintFade(false, false)
		local thread = task.delay(duration, function()
			if not self._active and not self._destroyed then
				self.gui.Enabled = false
			end
		end)
		self._visualTrove:Add(thread)
	end
	self._visibilityChangedEvent:Fire(false)
	return self
end

function Spotlight:SetShape(shape: string)
	self:_assertAlive()
	self._shape = normalizeShape(shape)
	self._config.Shape = self._shape
	self._cutoutCorner.CornerRadius = cornerRadius(self._shape)
	if self._target then
		self._target.shape = self._shape
	end
	return self
end

function Spotlight:SetPadding(padding: number | Vector2)
	self:_assertAlive()
	self._padding = normalizePadding(padding)
	self._config.Padding = padding
	if self._target then
		self._target.padding = self._padding
	end
	return self
end

function Spotlight:SetHint(text: string?)
	self:_assertAlive()
	self.hint.Text = text or ""
	self:_refreshHintFade(self._active, false)
	return self
end

function Spotlight:ShowHint()
	self:_assertAlive()
	self._hintEnabled = true
	self:_refreshHintFade(self._active, false)
	return self
end

function Spotlight:HideHint()
	self:_assertAlive()
	self._hintEnabled = false
	self:_refreshHintFade(false, false)
	return self
end

function Spotlight:SetInputBlocking(enabled: boolean)
	self:_assertAlive()
	self._inputBlocking = enabled
	self._config.BlockInput = enabled
	return self
end

function Spotlight:EnablePulse(amount: number?, speed: number?)
	self:_assertAlive()
	self._pulseEnabled = true
	self._pulseAmount = amount or self._config.PulseAmount
	self._pulseSpeed = speed or self._config.PulseSpeed
	self._pulseClock = 0
	return self
end

function Spotlight:DisablePulse()
	self:_assertAlive()
	self._pulseEnabled = false
	self._pulseClock = 0
	if self._highlight then
		self._highlight.OutlineTransparency = 0.08
	end
	return self
end

function Spotlight:ClearTarget()
	self:_assertAlive()
	self._target = nil
	self._targetTrove:Clean()
	self._highlight = nil
	self._targetOnScreen = true
	self._snapNext = false
	return self
end

function Spotlight:_setTarget(target: any, targetOptions: TargetOptions?)
	self:_assertAlive()
	self._targetTrove:Clean()
	self._highlight = nil

	local options = targetOptions or {}
	local descriptor = {
		object = nil,
		position = nil,
		kind = nil,
		padding = normalizePadding(options.Padding or self._padding),
		hintPlacement = options.HintPlacement,
		offset = options.Offset or Vector2.zero,
		offsetX = options.OffsetX or 0,
		offsetY = options.OffsetY or 0,
		offsetYScale = options.OffsetYScale or 0,
		radius = options.Radius,
		shape = normalizeShape(options.Shape or self._shape),
	}

	if typeof(target) == "Vector3" then
		descriptor.kind = "World"
		descriptor.position = target
	elseif typeof(target) == "Instance" and target:IsA("GuiObject") then
		descriptor.kind = "Gui"
		descriptor.object = target
	elseif typeof(target) == "Instance"
		and (target:IsA("BasePart") or target:IsA("Model") or target:IsA("Attachment"))
	then
		descriptor.kind = "World"
		descriptor.object = target
	else
		error("Spotlight target must be a GuiObject, BasePart, Model, Attachment, or Vector3", 3)
	end

	self._target = descriptor
	self._shape = descriptor.shape
	self._cutoutCorner.CornerRadius = cornerRadius(descriptor.shape)
	self._snapNext = if options.Snap == nil then true else options.Snap
	self._hasLayout = false

	local hintText = options.Hint
	if hintText == nil then
		hintText = options.Text
	end
	if hintText ~= nil then
		self:SetHint(hintText)
	end

	if descriptor.object then
		local object = descriptor.object
		self._targetTrove:Connect(object.Destroying, function()
			self:_loseTarget(object)
		end)
		local shouldHighlight = descriptor.kind == "World"
			and self._config.WorldHighlight
			and options.Highlight ~= false
		self:_setHighlight(object, shouldHighlight)
	end

	return self
end

function Spotlight:SetTarget(target: GuiObject | BasePart | Model | Attachment | Vector3, options: TargetOptions?)
	return self:_setTarget(target, options)
end

function Spotlight:FocusUI(
	ui: GuiObject,
	padding: number | Vector2?,
	text: string?,
	offsetX: number?,
	offsetY: number?,
	offsetYScale: number?
)
	return self:_setTarget(ui, {
		Padding = padding,
		Hint = text,
		OffsetX = offsetX,
		OffsetY = offsetY,
		OffsetYScale = offsetYScale,
	})
end

function Spotlight:FollowUI(
	ui: GuiObject,
	padding: number | Vector2?,
	text: string?,
	offsetX: number?,
	offsetY: number?,
	offsetYScale: number?
)
	return self:FocusUI(ui, padding, text, offsetX, offsetY, offsetYScale)
end

function Spotlight:FocusWorld(position: Vector3, radius: number?, text: string?)
	return self:_setTarget(position, {
		Radius = radius or 4,
		Hint = text,
		Highlight = false,
	})
end

function Spotlight:FollowPart(instance: BasePart | Model | Attachment, text: string?, options: TargetOptions?)
	local merged = {}
	if options then
		for key, value in options :: any do
			merged[key] = value
		end
	end
	if text ~= nil then
		merged.Hint = text
	end
	return self:_setTarget(instance, merged)
end

function Spotlight:SetSteps(steps: { Step })
	self:_assertAlive()
	self._steps = table.clone(steps)
	self._stepIndex = 0
	return self
end

function Spotlight:Next()
	self:_assertAlive()
	self._stepIndex += 1
	local step = self._steps[self._stepIndex]
	if not step then
		self:Hide()
		self._completedEvent:Fire()
		return self
	end

	local options = {}
	if step.Options then
		for key, value in step.Options :: any do
			options[key] = value
		end
	end
	options.Padding = step.Padding or options.Padding
	options.Hint = step.Hint or step.Text or options.Hint
	options.Shape = step.Shape or options.Shape
	options.Radius = step.Radius or options.Radius

	local target = step.Target or step.UI or step.Part or step.World
	if target then
		self:SetTarget(target, options)
	elseif options.Hint ~= nil then
		self:SetHint(options.Hint)
	end

	if step.Shape then
		self:SetShape(step.Shape)
	end
	if step.Pulse then
		local amount = if typeof(step.Pulse) == "number" then step.Pulse else nil
		self:EnablePulse(amount, step.PulseSpeed)
	else
		self:DisablePulse()
	end

	if step.OnShow then
		task.spawn(step.OnShow, self._stepIndex, step)
	end
	self._stepChangedEvent:Fire(self._stepIndex, step)
	return self
end

function Spotlight:Start()
	self:_assertAlive()
	self._stepIndex = 0
	self:Show()
	return self:Next()
end

function Spotlight:Skip(reason: any?)
	self:_assertAlive()
	self._skipReason = reason
	self:Hide()
	self._skippedEvent:Fire(reason)
	return self
end

function Spotlight:IsVisible(): boolean
	return self._active
end

function Spotlight:GetStepIndex(): number
	return self._stepIndex
end

function Spotlight:Destroy()
	if self._destroyed then
		return
	end
	self:Hide(true)
	self._destroyed = true
	self._trove:Destroy()
end

Spotlight.create = Spotlight.new
Spotlight.New = Spotlight.new

return Spotlight
