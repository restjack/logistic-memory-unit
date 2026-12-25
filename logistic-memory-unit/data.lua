-- Four Memory Unit variants that sit on the logistic network, one per logistic mode, tinted to match
-- the vanilla chest of that mode so the colour language players already know carries over.
--
-- Logistic mode is a prototype-level property in 2.0 - it cannot be switched at runtime - so one
-- prototype per mode is not a stylistic choice, it is the only way to offer more than one behaviour.
--
-- Graphics are notnotmelon's, from deep-storage-unit, COPIED into this mod under MIT with attribution in
-- LICENSE rather than referenced by path. Referencing `__deep-storage-unit__/...` forced a hard
-- dependency on that exact internal mod name - which meant this mod could not run alongside Memory
-- Storage (Continued), whose internal name is different. Owning the files makes it standalone.
--
-- active-provider is deliberately absent. An active provider pushes its contents into storage chests, and
-- a container with unlimited contents would push forever and bury the network.

-- Two strengths of the same hue. The entity tint is deliberately faint: it washes a 3x3 building that
-- players see constantly, and at full strength it reads as a recoloured building rather than a Memory
-- Unit with a stripe of meaning on it. The icon tint is stronger, because a 32px icon in a crafting list
-- or a filter slot has almost no area to carry the hue and goes muddy if treated the same way.
local ENTITY_TINT_STRENGTH = 0.30
local ICON_TINT_STRENGTH = 0.75

local function soften(tint, strength)
	return {
		r = 1 - (1 - tint.r) * strength,
		g = 1 - (1 - tint.g) * strength,
		b = 1 - (1 - tint.b) * strength,
	}
end

local variants = {
	{
		mode = "passive-provider",
		suffix = "passive-provider",
		-- Vanilla passive provider: red.
		tint = {r = 1.00, g = 0.45, b = 0.45},
		order = "a",
		chest = "passive-provider-chest",
		-- Providers exist to be drained by bots, so keep the visible inventory as full as possible.
		comfortable_fraction = 0.9,
		logistic_slots = 0,
	},
	{
		mode = "storage",
		suffix = "storage",
		-- Vanilla storage chest: yellow.
		tint = {r = 1.00, g = 0.85, b = 0.35},
		order = "b",
		chest = "storage-chest",
		-- A storage unit is a sink: swallow almost everything so bots always have somewhere to put things.
		comfortable_fraction = 0.1,
		logistic_slots = 1,
	},
	{
		mode = "buffer",
		suffix = "buffer",
		-- Vanilla buffer chest: green.
		tint = {r = 0.45, g = 1.00, b = 0.50},
		order = "c",
		chest = "buffer-chest",
		comfortable_fraction = 0.5,
		logistic_slots = 12,
	},
	{
		mode = "requester",
		suffix = "requester",
		-- Vanilla requester chest: blue.
		tint = {r = 0.45, g = 0.65, b = 1.00},
		order = "d",
		chest = "requester-chest",
		-- Requesters pull in and hand off to storage, so keep the visible inventory low.
		comfortable_fraction = 0.25,
		logistic_slots = 12,
	},
}

local function unit_picture(tint)
	return {
		layers = {
			{
				filename = "__logistic-memory-unit__/graphics/entity/memory-unit.png",
				priority = "high",
				width = 256,
				height = 256,
				shift = {0.59375, 0},
				tint = tint,
				hr_version = {
					filename = "__logistic-memory-unit__/graphics/entity/hr-memory-unit.png",
					priority = "high",
					width = 512,
					height = 512,
					scale = 0.5,
					shift = {0.59375, 0},
					tint = tint,
				},
			},
		},
	}
end

local function unit_icons(tint, overlay)
	local icons = {
		{
			icon = "__logistic-memory-unit__/graphics/icon/memory-unit.png",
			icon_size = 64,
			tint = tint,
		},
	}
	if overlay then
		icons[#icons + 1] = {
			icon = "__logistic-memory-unit__/graphics/icon/packing-tape-50.png",
			icon_size = 64,
		}
	end
	return icons
end

local prototypes = {}

for _, v in pairs(variants) do
	local name = "logistic-memory-unit-" .. v.suffix
	local packed = name .. "-with-tags"

	local entity_tint = soften(v.tint, ENTITY_TINT_STRENGTH)
	local icon_tint = soften(v.tint, ICON_TINT_STRENGTH)

	prototypes[#prototypes + 1] = {
		type = "item",
		name = name,
		icons = unit_icons(icon_tint),
		stack_size = 10,
		place_result = name,
		order = "c[memory-units]-b[logistic-memory-unit]-" .. v.order,
		subgroup = "storage",
		flags = {"primary-place-result"},
	}

	-- The packed item carries the contents when the unit is mined, exactly as deep-storage-unit does.
	-- Contents must survive a pickup, or an unlimited store becomes a trap the first time you move it.
	prototypes[#prototypes + 1] = {
		type = "item-with-tags",
		name = packed,
		icons = unit_icons(icon_tint, true),
		weight = 10000000,
		stack_size = 1,
		place_result = name,
		order = "c[memory-units]-b[logistic-memory-unit]-" .. v.order .. "-packed",
		subgroup = "storage",
		localised_name = {"item-name.logistic-memory-unit-with-tags", {"entity-name." .. name}},
		flags = {"not-stackable"},
		hidden = true,
	}

	prototypes[#prototypes + 1] = {
		type = "logistic-container",
		name = name,
		logistic_mode = v.mode,
		max_logistic_slots = v.logistic_slots > 0 and v.logistic_slots or nil,
		icons = unit_icons(icon_tint),
		-- Matches the Memory Unit's 300. The visible inventory is the whole working buffer - what bots can
		-- reach, and what a player can dump into in one go - so 48 slots meant a 480-item window for a
		-- stack-size-10 item, which ran dry under bot load and felt tiny by hand.
		inventory_size = 300,
		inventory_type = "with_filters_and_bar",
		enable_inventory_bar = false,
		not_inventory_moveable = true,
		picture = unit_picture(entity_tint),
		max_health = 3000,
		minable = {mining_time = 1, result = name},
		corpse = "big-remnants",
		open_sound = {filename = "__base__/sound/metallic-chest-open.ogg", volume = 0.6},
		close_sound = {filename = "__base__/sound/metallic-chest-close.ogg", volume = 0.9},
		-- Must match deep-storage-unit's, because we draw its sprite. The first version kept the sprite
		-- but used a 2.4-tile collision box under 6 tiles of artwork, so the player could walk through
		-- the edges of the building and it sat visibly off-centre against its own footprint.
		selection_box = {{-3, -3}, {3, 3}},
		collision_box = {{-2.7, -2.7}, {2.7, 2.7}},
		flags = {"placeable-neutral", "player-creation", "not-rotatable"},
	}

	prototypes[#prototypes + 1] = {
		type = "recipe",
		name = name,
		-- Vanilla ingredients only. Requiring a Memory Unit would reintroduce the hard dependency this
		-- mod just escaped, and there is no way to say "either of these two mods" in Factorio.
		ingredients = {
			{type = "item", name = "steel-chest",             amount = 4},
			{type = "item", name = "energy-shield-equipment", amount = 4},
			{type = "item", name = v.chest,                   amount = 2},
			{type = "item", name = "processing-unit",         amount = 20},
		},
		results = {{type = "item", name = name, amount = 1}},
		enabled = false,
	}
end

-- A hidden constant combinator per unit, publishing the unit's total to the circuit network.
--
-- THIS IS NOT A CONVENIENCE FEATURE. A Factorio mod's `storage` is keyed to its internal mod name, so if
-- this mod is ever renamed, forked or republished under another name, every unit in every save becomes
-- an orphan and its stored amount is gone. Memory Storage and Fluid Memory Storage survived exactly that
-- only because each unit mirrors its total into a combinator - a world entity, readable by the new name.
-- This is that mirror. Reading it on the circuit network is a welcome side effect, not the reason.
--
-- It has to exist before the mod is published: publishing fixes the internal name in every save that
-- loads it, and after that a rename costs players their contents with no way back.
local nothing = {
	filename = "__logistic-memory-unit__/graphics/entity/nothing.png",
	priority = "extra-high",
	size = 1,
}

local combinator_wire_points = {green = {0.25, -0.15}, red = {-0.15, 0.1}}
combinator_wire_points = {shadow = combinator_wire_points, wire = combinator_wire_points}
combinator_wire_points = {combinator_wire_points, combinator_wire_points,
                          combinator_wire_points, combinator_wire_points}

prototypes[#prototypes + 1] = {
	type = "constant-combinator",
	name = "logistic-memory-unit-combinator",
	localised_name = {"entity-name.logistic-memory-unit-combinator"},
	circuit_wire_connection_points = combinator_wire_points,
	circuit_wire_max_distance = 9,
	item_slot_count = 1,
	collision_box = {{-0.5, -0.5}, {0.5, 0.5}},
	selection_box = {{-0.5, -0.5}, {0.5, 0.5}},
	collision_mask = {layers = {}},
	sprites = nothing,
	activity_led_sprites = nothing,
	activity_led_light_offsets = {{0, 0}, {0, 0}, {0, 0}, {0, 0}},
	icons = unit_icons({r = 1, g = 1, b = 1}),
	quality_indicator_scale = 0,
	selection_priority = 51,
	remove_decoratives = "false",
	hidden = true,
	flags = {
		"placeable-neutral", "not-deconstructable", "not-flammable", "not-upgradable",
		"not-rotatable", "hide-alt-info", "placeable-off-grid",
	},
}

-- One hidden power sink, shared by all four variants. Same construction as deep-storage-unit's: an
-- electric-energy-interface parked on the unit's tile, whose draw the control script rewrites as the
-- stored count changes. The unit itself is a container and cannot consume power, which is why this
-- exists at all.
prototypes[#prototypes + 1] = {
	type = "electric-energy-interface",
	name = "logistic-memory-unit-powersource",
	localised_name = {"entity-name.logistic-memory-unit-powersource"},
	energy_source = {
		type = "electric",
		usage_priority = "secondary-input",
		buffer_capacity = "1J",
	},
	energy_usage = "1000W",
	collision_box = {{-2.7, -2.7}, {2.7, 2.7}},
	collision_mask = {layers = {}},
	icons = unit_icons({r = 1, g = 1, b = 1}),
	quality_indicator_scale = 0,
	selectable_in_game = false,
	remove_decoratives = "false",
	hidden = true,
	flags = {
		"placeable-neutral", "not-selectable-in-game", "not-rotatable",
		"not-flammable", "placeable-off-grid",
	},
}

prototypes[#prototypes + 1] = {
	type = "technology",
	name = "logistic-memory-unit",
	icon = "__logistic-memory-unit__/graphics/technology/memory-unit.png",
	icon_size = 128,
	effects = {
		{type = "unlock-recipe", recipe = "logistic-memory-unit-passive-provider"},
		{type = "unlock-recipe", recipe = "logistic-memory-unit-storage"},
		{type = "unlock-recipe", recipe = "logistic-memory-unit-buffer"},
		{type = "unlock-recipe", recipe = "logistic-memory-unit-requester"},
	},
	-- "memory-unit" is deep-storage-unit's technology, under either its original or its fork name. Only
	-- require it when one of them is actually installed, or this mod cannot be researched on its own.
	prerequisites = (mods["deep-storage-unit"] or mods["deep-storage-unit-continued"])
		and {"memory-unit", "logistic-system"}
		or {"logistic-system", "energy-shield-equipment"},
	unit = {
		count = 300,
		ingredients = {
			{"automation-science-pack", 1},
			{"logistic-science-pack",   1},
			{"chemical-science-pack",   1},
			{"utility-science-pack",    1},
		},
		time = 30,
	},
}

-- The arrows on the panel's insert and extract buttons. Memory Storage defines the same two as "bulk-insert"
-- and "bulk-extract"; using those names here crashed the panel for everyone without that mod.
for _, action in pairs{"insert", "extract"} do
	prototypes[#prototypes + 1] = {
		type = "sprite",
		name = "lmu-bulk-" .. action,
		filename = "__logistic-memory-unit__/graphics/icon/bulk-" .. action .. ".png",
		size = {100, 100},
		flags = {"gui-icon"},
	}
end

data:extend(prototypes)
