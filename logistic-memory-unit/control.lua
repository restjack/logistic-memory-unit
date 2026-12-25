-- One controller for all four logistic memory unit variants.
--
-- The storage model is deep-storage-unit's, deliberately: a hidden count in `storage`, a visible chest
-- inventory kept near a "comfortable" level, and a packed item carrying the contents when mined. What
-- differs is that the chest is a logistic-container, so bots insert and remove from the visible part
-- while the unlimited part sits behind it.
--
-- The comfortable level is what makes each variant behave like its colour suggests: a provider keeps its
-- inventory nearly full so bots always have something to take, a storage unit keeps it nearly empty so
-- bots always have somewhere to put things.

require "gui"
local filters = require "filters"

local UPDATE_RATE = 15
local UPDATE_SLOTS = 4

-- Where the hidden combinator sits relative to the unit. Adoption after a rename finds it by looking
-- here, so this offset is effectively part of the save format - changing it strands old units.
local COMBINATOR_SHIFT = {x = 2.25, y = 1.75}

-- Publish the unit's total to the circuit network. Also the only copy of that number outside this mod's
-- own `storage`, which is what makes the mod survivable across a rename - see data.lua.
local function update_combinator(unit_data, total)
	local combinator = unit_data.combinator
	if not (combinator and combinator.valid) then return end
	local control = combinator.get_or_create_control_behavior()
	local section = control.get_section(1)
	if not section then return end
	local count = math.min(2147483647, math.floor(total))  -- a circuit signal is a 32-bit int
	section.set_slot(1, {
		value = {type = "item", name = unit_data.item, quality = unit_data.quality or "normal"},
		min = count,
		max = count,
	})
end

-- Power, matching the Memory Unit exactly: draw scales as (stacks stored) ^ 0.35 against the setting
-- the player already chose for Memory Units, plus a flat base. Deliberately the same table, the same
-- exponent and the same runtime setting (`memory-unit-power-usage`, owned by deep-storage-unit;
-- without that mod the setting does not exist and its default, 300kW, applies) - a logistic variant that hoards for free would be strictly better than the mod it
-- is built from, and the escalating power cost of hoarding is the whole point of a Memory Unit.
local POWER_USAGES = {
	["0W"] = 0,
	["60kW"] = 1000,
	["180kW"] = 3000,
	["300kW"] = 5000,
	["480kW"] = 8000,
	["600kW"] = 10000,
	["1.2MW"] = 20000,
	["2.4MW"] = 40000,
	["3.6MW"] = 40000 / 2.4 * 3.6,
	["5MW"] = 40000 / 2.4 * 5,
	["10MW"] = 40000 / 2.4 * 10,
	["20MW"] = 40000 / 2.4 * 20,
	["50MW"] = 40000 / 2.4 * 50,
}
local BASE_USAGE = 1000000 / 60

local function update_power_usage(unit_data, total_count)
	local powersource = unit_data.powersource
	if not (powersource and powersource.valid) then return end
	local setting = settings.global["memory-unit-power-usage"]
	local per_stack = POWER_USAGES[setting and setting.value or "300kW"] or 5000
	local usage = (math.ceil(total_count / (unit_data.stack_size or 1000)) ^ 0.35) * per_stack + BASE_USAGE
	powersource.power_usage = usage
	powersource.electric_buffer_size = usage
end

-- Under-powered units stop moving items, exactly as a Memory Unit does. Without this the power cost
-- would be decorative: the unit would draw whatever it liked and keep working regardless.
local function has_power(unit_data)
	local powersource = unit_data.powersource
	if not (powersource and powersource.valid) then return false end
	if powersource.energy < powersource.electric_buffer_size * 0.9 then
		if powersource.energy ~= 0 then
			rendering.draw_sprite{
				sprite = "utility.electricity_icon",
				x_scale = 0.5,
				y_scale = 0.5,
				target = unit_data.entity,
				surface = unit_data.entity.surface,
				time_to_live = 30,
			}
		end
		return false
	end
	return true
end

-- Kept in sync with data.lua by name. comfortable_fraction is the share of the chest's slots that stay
-- filled; the rest of the contents live in the hidden count.
local VARIANTS = {
	["logistic-memory-unit-passive-provider"] = {comfortable_fraction = 0.9},
	["logistic-memory-unit-storage"]          = {comfortable_fraction = 0.1},
	["logistic-memory-unit-buffer"]           = {comfortable_fraction = 0.5},
	["logistic-memory-unit-requester"]        = {comfortable_fraction = 0.25},
}

local function setup()
	storage.units = storage.units or {}
	if remote.interfaces["PickerDollies"] then
		for name in pairs(VARIANTS) do
			remote.call("PickerDollies", "add_blacklist_name", name, true)
		end
	end
end

script.on_init(setup)

-- A mod change can rename or remove the item a unit holds, or its quality. Every call that names a missing
-- prototype is an error, so without this the save stops working. A removed item is gone from vanilla chests
-- as well; the unit goes back to having no item. A removed quality falls back to normal, as the engine does.
local function follow_migrations(unit_data, migrations)
	if not unit_data.item then return end
	local new_name = migrations.item and migrations.item[unit_data.item]
	if new_name and new_name ~= "" then unit_data.item = new_name end
	local new_quality = migrations.quality and migrations.quality[unit_data.quality]
	if new_quality and new_quality ~= "" then unit_data.quality = new_quality end
	if not prototypes.quality[unit_data.quality or "normal"] then unit_data.quality = "normal" end

	local prototype = prototypes.item[unit_data.item]
	if prototype then
		unit_data.stack_size = prototype.stack_size
		return
	end

	log("Item " .. unit_data.item .. " no longer exists, so a logistic memory unit lost " .. unit_data.count)
	unit_data.item = nil
	unit_data.quality = nil
	unit_data.stack_size = nil
	unit_data.comfortable = nil
	unit_data.count = 0
	local text = unit_data.text and rendering.get_object_by_id(unit_data.text)
	if text then text.destroy() end
	unit_data.text = nil
	for i = 1, #unit_data.inventory do
		unit_data.inventory.set_filter(i, nil)
	end
	if unit_data.combinator and unit_data.combinator.valid then
		local section = unit_data.combinator.get_or_create_control_behavior().get_section(1)
		if section then section.clear_slot(1) end
	end
end

script.on_configuration_changed(function(event)
	setup()

	for _, unit_data in pairs(storage.units) do
		if unit_data.entity.valid then follow_migrations(unit_data, event.migrations or {}) end
	end

	-- comfortable is computed once from the slot count and cached on the unit, so a change to
	-- inventory_size leaves every existing unit working to the old figure - a unit built when the chest
	-- had 48 slots would keep a 48-slot buffer forever in a 300-slot chest. Recompute on load.
	-- Units built before the combinator existed have none. Give them one, or they would be exactly the
	-- orphans this whole mechanism is meant to prevent.
	for _, unit_data in pairs(storage.units) do
		if unit_data.entity.valid and not (unit_data.combinator and unit_data.combinator.valid) then
			local e = unit_data.entity
			local existing = e.surface.find_entity("logistic-memory-unit-combinator",
				{e.position.x + COMBINATOR_SHIFT.x, e.position.y + COMBINATOR_SHIFT.y})
			unit_data.combinator = existing or e.surface.create_entity{
				name = "logistic-memory-unit-combinator",
				position = {e.position.x + COMBINATOR_SHIFT.x, e.position.y + COMBINATOR_SHIFT.y},
				force = e.force_index,
				quality = e.quality,
			}
			if unit_data.combinator then
				unit_data.combinator.operable = false
				unit_data.combinator.destructible = false
				if unit_data.item then
					update_combinator(unit_data, unit_data.count +
						unit_data.inventory.get_item_count{name = unit_data.item, quality = unit_data.quality})
				end
			end
		end
	end

	for _, unit_data in pairs(storage.units) do
		if unit_data.entity.valid and unit_data.stack_size then
			unit_data.comfortable = math.floor(
				unit_data.stack_size * #unit_data.inventory * unit_data.comfortable_fraction)
			-- Units saved by 0.2.1 or older have no storage filter, and units whose item was chosen with the
			-- insert button have no slot filters either.
			filters.set_filters(unit_data)
		end
	end
end)

local function detect_item(unit_data)
	for _, stack in pairs(unit_data.inventory.get_contents()) do
		local prototype = prototypes.item[stack.name]
		if prototype and prototype.get_spoil_ticks() == 0 then
			unit_data.item = stack.name
			unit_data.quality = stack.quality or "normal"
			unit_data.stack_size = prototype.stack_size
			unit_data.comfortable =
				math.floor(unit_data.stack_size * #unit_data.inventory * unit_data.comfortable_fraction)
			filters.set_filters(unit_data)
			return true
		end
	end
	return false
end

local function update_unit(unit_data, unit_number, force)
	local entity = unit_data.entity
	if not entity.valid then
		if unit_data.powersource and unit_data.powersource.valid then unit_data.powersource.destroy() end
		if unit_data.combinator and unit_data.combinator.valid then unit_data.combinator.destroy() end
		storage.units[unit_number] = nil
		return
	end
	if not (unit_data.powersource and unit_data.powersource.valid) then
		-- The sink is gone but the unit is not. Rebuild it rather than leaving a unit that works for free.
		unit_data.powersource = entity.surface.create_entity{
			name = "logistic-memory-unit-powersource",
			position = entity.position,
			force = entity.force_index,
		}
		if unit_data.powersource then unit_data.powersource.destructible = false end
	end

	if unit_data.item then filters.set_storage_filter(unit_data) end

	if not force and not has_power(unit_data) then return end

	if unit_data.item == nil and not detect_item(unit_data) then return end

	local inventory = unit_data.inventory
	local item, quality = unit_data.item, unit_data.quality
	local held = inventory.get_item_count{name = item, quality = quality}
	local comfortable = unit_data.comfortable

	if held > comfortable then
		-- Absorb the excess into the unlimited store.
		unit_data.count = unit_data.count +
			inventory.remove{name = item, count = held - comfortable, quality = quality}
	elseif held < comfortable and unit_data.count > 0 then
		-- Top the visible inventory back up so bots have something to take.
		local to_add = math.floor(math.min(comfortable - held, unit_data.count))
		if to_add > 0 then
			unit_data.count = unit_data.count - entity.insert{name = item, count = to_add, quality = quality}
		end
	end

	update_power_usage(unit_data, unit_data.count + held)
	update_combinator(unit_data, unit_data.count + held)

	-- Update one persistent render object rather than drawing a fresh short-lived one every pass. The
	-- first version used time_to_live, which made the number visibly flash on the building as each copy
	-- expired a tick before its replacement appeared. shared.lua's update_display_text in
	-- deep-storage-unit is the model.
	local text = tostring(math.floor(unit_data.count + held))
	local existing = unit_data.text and rendering.get_object_by_id(unit_data.text)
	if existing then
		existing.text = text
	else
		unit_data.text = rendering.draw_text{
			text = text,
			surface = entity.surface,
			target = entity,
			color = {1, 1, 1},
			alignment = "center",
			scale = 1.5,
			only_in_alt_mode = true,
		}.id
	end
end

script.on_nth_tick(UPDATE_RATE, function(event)
	local slot = event.tick % UPDATE_SLOTS
	for unit_number, unit_data in pairs(storage.units) do
		if unit_data.lag_id == slot then update_unit(unit_data, unit_number) end
	end
end)

local function on_created(event)
	local entity = event.entity

	-- The duplication fix from deep-storage-unit, applied from the first version rather than after three
	-- bug reports: a ghost must never carry stored contents, or any ghost-mediated build restores them
	-- into the new entity while the packed item stays in inventory.
	if entity.name == "entity-ghost" and VARIANTS[entity.ghost_name] then
		entity.tags = nil
		return
	end

	local variant = VARIANTS[entity.name]
	if not variant then return end

	local powersource = entity.surface.create_entity{
		name = "logistic-memory-unit-powersource",
		position = entity.position,
		force = entity.force_index,
		quality = entity.quality,
	}
	if powersource then powersource.destructible = false end

	local combinator = entity.surface.create_entity{
		name = "logistic-memory-unit-combinator",
		position = {entity.position.x + COMBINATOR_SHIFT.x, entity.position.y + COMBINATOR_SHIFT.y},
		force = entity.force_index,
		quality = entity.quality,
	}
	if combinator then
		combinator.operable = false
		combinator.destructible = false
	end

	local inventory = entity.get_inventory(defines.inventory.chest)
	local unit_data = {
		entity = entity,
		inventory = inventory,
		powersource = powersource,
		combinator = combinator,
		count = 0,
		comfortable_fraction = variant.comfortable_fraction,
		lag_id = math.random(0, UPDATE_SLOTS - 1),
	}
	storage.units[entity.unit_number] = unit_data
	update_power_usage(unit_data, 0)

	local consumed = event.consumed_items
	local tags = event.tags
		or (consumed and not consumed.is_empty() and consumed[1].valid_for_read
			and consumed[1].is_item_with_tags and consumed[1].tags)
		or nil

	if tags and tags.name and prototypes.item[tags.name] then
		unit_data.item = tags.name
		unit_data.quality = tags.quality and prototypes.quality[tags.quality] and tags.quality or "normal"
		unit_data.count = tags.count or 0
		unit_data.stack_size = prototypes.item[tags.name].stack_size
		unit_data.comfortable =
			math.floor(unit_data.stack_size * #inventory * variant.comfortable_fraction)
		filters.set_filters(unit_data)
		-- force: a unit placed from a packed item must fill its visible inventory immediately, before its
		-- powersource has had a tick to charge, or it would sit empty until the buffer fills.
		update_unit(unit_data, entity.unit_number, true)
	end
end

for _, e in pairs{
	defines.events.on_built_entity,
	defines.events.on_robot_built_entity,
	defines.events.script_raised_built,
	defines.events.script_raised_revive,
	defines.events.on_space_platform_built_entity,
} do script.on_event(e, on_created) end

local function pre_mined(event)
	local entity = event.entity
	if not VARIANTS[entity.name] then return end

	local unit_data = storage.units[entity.unit_number]
	if not unit_data or not unit_data.item then return end

	-- Pull the visible contents into the count first, so the packed item carries everything.
	local held = unit_data.inventory.get_item_count{name = unit_data.item, quality = unit_data.quality}
	if held > 0 then
		unit_data.count = unit_data.count +
			unit_data.inventory.remove{name = unit_data.item, count = held, quality = unit_data.quality}
	end
end

for _, e in pairs{
	defines.events.on_pre_player_mined_item,
	defines.events.on_robot_pre_mined,
	defines.events.on_marked_for_deconstruction,
	defines.events.on_space_platform_pre_mined,
} do script.on_event(e, pre_mined) end

local function on_destroyed(event)
	local entity = event.entity
	if not VARIANTS[entity.name] then return end

	local unit_data = storage.units[entity.unit_number]
	if not unit_data then return end
	storage.units[entity.unit_number] = nil
	if unit_data.powersource and unit_data.powersource.valid then unit_data.powersource.destroy() end
	if unit_data.combinator and unit_data.combinator.valid then unit_data.combinator.destroy() end

	local buffer = event.buffer
	if buffer and unit_data.item and unit_data.count > 0 then
		buffer.clear()
		buffer.insert{
			name = entity.name .. "-with-tags",
			count = 1,
			quality = entity.quality.name,
			tags = {name = unit_data.item, count = unit_data.count, quality = unit_data.quality},
			custom_description = {
				"item-description.logistic-memory-unit-with-tags",
				unit_data.count,
				unit_data.item,
				unit_data.quality,
			},
		}
	end
end

for _, e in pairs{
	defines.events.on_player_mined_entity,
	defines.events.on_robot_mined_entity,
	defines.events.on_entity_died,
	defines.events.script_raised_destroy,
	defines.events.on_space_platform_mined_entity,
} do script.on_event(e, on_destroyed) end
