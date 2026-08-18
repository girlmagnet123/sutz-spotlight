# sutzSpotlight

`sutzSpotlight` is a client-side Roblox/Luau module for creating guided tutorials, onboarding flows, and feature tours. It darkens the screen while leaving a highlighted cutout around a UI element or 3D-world target, helping players see exactly where to look or click.

The spotlight follows moving targets automatically and supports hint text, multiple cutout shapes, pulsing, world highlights, off-screen indicators, optional input blocking, and multi-step tutorial sequences.

## Features

- Focus on a `GuiObject`, `BasePart`, `Model`, `Attachment`, or `Vector3`
- Follow moving UI and world targets every frame
- Use circle, square, rounded, or rectangle cutouts
- Display tutorial instructions beside the current target
- Build ordered, multi-step tutorials
- Optionally block pointer input outside the cutout
- Highlight 3D objects and point toward off-screen targets
- Clean up created instances and connections through Trove

## Installation

1. Copy [`sutzSpotlight.luau`](./sutzSpotlight.luau) into your game as a ModuleScript named `sutzSpotlight`.
2. Place a compatible `trove` ModuleScript beside it.
3. Require and create the spotlight from a client `LocalScript`.

For example:

```text
ReplicatedStorage
`-- Modules
    |-- sutzSpotlight  (ModuleScript)
    `-- trove          (ModuleScript)
```

The repository does not currently include `trove`. The module loads it with:

```lua
local Trove = require(script.Parent:WaitForChild("trove"))
```

## Quick start

Place this example in a `LocalScript`, such as one inside `StarterPlayerScripts` or `StarterGui`:

```lua
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Spotlight = require(ReplicatedStorage.Modules.sutzSpotlight)

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
local mainGui = playerGui:WaitForChild("MainGui")
local playButton = mainGui:WaitForChild("PlayButton")

local tutorial = Spotlight.new({
	OverlayTransparency = 0.35,
	BlockInput = true,
})

tutorial:FocusUI(playButton, 14, "Click Play to begin!")
tutorial:EnablePulse(6, 2)
tutorial:Show()

playButton.Activated:Once(function()
	tutorial:Destroy()
end)
```

`BlockInput = true` intercepts pointer input outside the cutout while leaving the cutout's rectangular area interactive. The default is `false`, which makes the entire overlay click-through.

## Multi-step tutorial

`sutzSpotlight` manages the spotlight and current step, but it does not create Next or Skip buttons. Connect `Next()` and `Skip()` to your own interface or gameplay events.

```lua
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Spotlight = require(ReplicatedStorage.Modules.sutzSpotlight)

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
local mainGui = playerGui:WaitForChild("MainGui")
local nextButton = mainGui:WaitForChild("TutorialNext")

local tutorial = Spotlight.new({
	BlockInput = false,
	Shape = "Rounded",
	Padding = 12,
})

tutorial:SetSteps({
	{
		Target = mainGui.PlayButton,
		Text = "Start a new game here.",
		Pulse = true,
	},
	{
		Target = mainGui.InventoryButton,
		Text = "Your collected items appear here.",
		Shape = "Circle",
		Padding = 16,
	},
	{
		Target = workspace:WaitForChild("QuestBoard"),
		Text = "Visit the quest board to choose a mission.",
		Options = {
			Highlight = true,
		},
	},
})

local nextConnection = nextButton.Activated:Connect(function()
	tutorial:Next()
end)

tutorial.Completed:Once(function()
	nextConnection:Disconnect()
	tutorial:Destroy()
end)

tutorial:Start()
```

`Start()` shows the overlay and opens the first step. Each call to `Next()` advances the tutorial. Calling it after the final step hides the overlay and fires `Completed`.

## Targeting

| Target | Example |
| --- | --- |
| UI element | `tutorial:FocusUI(button, 12, "Click here")` |
| Part, model, or attachment | `tutorial:FollowPart(workspace.NPC, "Talk to this character")` |
| World position | `tutorial:FocusWorld(Vector3.new(0, 5, 0), 4, "Go here")` |
| Any supported target with options | `tutorial:SetTarget(target, { Shape = "Circle", Padding = 16 })` |

Supported shape names are `"Circle"`, `"Square"`, `"Rounded"`, and `"Rectangle"`. Lowercase names and aliases such as `"oval"`, `"round"`, and `"rect"` also work.

Common per-target options include:

```lua
tutorial:SetTarget(target, {
	Hint = "Helpful text",
	Padding = Vector2.new(16, 10),
	Shape = "Rounded",
	HintPlacement = "Top", -- Auto, Top, Bottom, Left, or Right
	Offset = Vector2.new(0, -8),
	Radius = 5,             -- Used for world positions
	Highlight = true,       -- Used for parts and models
	Snap = true,
})
```

## Main API

| Method | Purpose |
| --- | --- |
| `Spotlight.new(options?)` | Create a spotlight controller |
| `Configure(options)` | Update its appearance or behavior |
| `SetTarget(target, options?)` | Focus any supported target |
| `FocusUI(...)` / `FollowUI(...)` | Focus a UI object |
| `FocusWorld(...)` | Focus a world position |
| `FollowPart(...)` | Focus a part, model, or attachment |
| `Show()` / `Hide(immediate?)` | Show or hide the overlay |
| `SetHint(text)` | Change the instruction text |
| `SetShape(shape)` | Change the cutout shape |
| `SetPadding(padding)` | Change the space around the target |
| `SetInputBlocking(enabled)` | Toggle input blocking outside the cutout |
| `EnablePulse(amount?, speed?)` / `DisablePulse()` | Control the pulse animation |
| `SetSteps(steps)` | Set the tutorial sequence |
| `Start()` / `Next()` / `Skip(reason?)` | Control a tutorial sequence |
| `ClearTarget()` | Remove the current target |
| `IsVisible()` | Return whether the spotlight is active |
| `GetStepIndex()` | Return the current step number |
| `Destroy()` | Clean up the spotlight and all of its resources |

The most commonly customized constructor options are:

```lua
local tutorial = Spotlight.new({
	OverlayColor = Color3.new(0, 0, 0),
	OverlayTransparency = 0.32,
	OutlineColor = Color3.new(1, 1, 1),
	OutlineThickness = 2,
	TransitionTime = 0.24,
	Shape = "Rounded",
	Padding = 12,
	BlockInput = false,
	OffscreenIndicator = true,
	HintPlacement = "Auto",
	WorldHighlight = true,
})
```

See the exported `Options`, `TargetOptions`, and `Step` types near the top of [`sutzSpotlight.luau`](./sutzSpotlight.luau) for every available setting.

## Events

| Event | Arguments | When it fires |
| --- | --- | --- |
| `StepChanged` | `index, step` | A tutorial step is shown |
| `Completed` | none | The sequence moves past its final step |
| `Skipped` | `reason` | `Skip(reason)` is called |
| `VisibilityChanged` | `isVisible` | The overlay is shown or hidden |
| `TargetLost` | `target` | The current instance target is removed |

## Cleanup

Call `Destroy()` when the tutorial is no longer needed. This removes the generated `ScreenGui`, highlights, tweens, render-step connection, and events.

## License

This project is available under the [MIT License](./LICENSE).
