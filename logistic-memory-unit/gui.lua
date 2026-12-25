-- A panel beside the chest window, because without it the unit cannot explain itself.
--
-- The problem it solves, found in play on 2026-08-09: the chest shows only the *visible* buffer, which
-- is deliberately capped below its slot count (90% for a provider, 10% for a storage unit). A player
-- filling one sees it stop at 432 of 480 with four slots free and no indication that everything past
-- that went into unlimited storage. It looks broken, and there is no way to tell it is not.
--
-- So this shows the real total, and restores deep-storage-unit's bulk insert/extract buttons - the other
-- thing that was missing, and the reason filling one by hand was so tedious.

local filters = require "filters"

local VARIANTS = {
	["logistic-memory-unit-passive-provider"] = true,
	["logistic-memory-unit-storage"] = true,
	["logistic-memory-unit-buffer"] = true,
	["logistic-memory-unit-requester"] = true,
}

-- Deliberately NOT deep-storage-unit's approach. That mod replaces the container window with a hidden
-- one-slot item window, so you see a single slot and two arrows and never the chest. It looks tidy, but
-- it costs you drag-and-drop into the chest, and for these variants it would also hide the logistic
-- request panel, which lives in the container window and nowhere else.
--
-- So: keep the real chest window, and hang the things it cannot tell you beside it - the true total
-- including deep storage, and the bulk insert/extract arrows. Everything in one window, nothing hidden,
-- no redirect to bounce between.

local function format_power(energy)
	return string.format("%.2f", energy * 60 / 1000000) .. "MW"
end

local function compactify(n)
	if n >= 1000000000 then return string.format("%.1fG", n / 1000000000) end
	if n >= 1000000 then return string.format("%.1fM", n / 1000000) end
	if n >= 1000 then return string.format("%.1fk", n / 1000) end
	return tostring(math.floor(n))
end

local function update_gui(frame)
	local unit_data = storage.units[frame.tags.unit_number]
	if not unit_data or not unit_data.entity.valid then
		frame.destroy()
		return
	end

	local flow = frame.content_frame.content_flow
	local item = unit_data.item
	local visible = 0
	if item then
		visible = unit_data.inventory.get_item_count{name = item, quality = unit_data.quality}
	end

	if item then
		flow.stored_flow.stored_sprite.sprite = "item/" .. item
		flow.stored_flow.stored_label.caption = {
			"",
			{"", "[font=default-semibold][color=255,230,192]", prototypes.item[item].localised_name},
			{"", ":[/color][/font] ", compactify(unit_data.count + visible)},
		}
	end
	flow.stored_flow.visible = item ~= nil
	flow.empty_label.visible = item == nil

	-- The whole point: say plainly which part is reachable by bots and which is in deep storage, since
	-- the chest window next door only ever shows the first number.
	flow.split_label.visible = item ~= nil
	if item then
		flow.split_label.caption = {"gui-logistic-memory-unit.split", compactify(visible), compactify(unit_data.count)}
	end

	local powersource = unit_data.powersource
	if powersource and powersource.valid then
		flow.power_flow.power_bar.value = powersource.energy / math.max(1, powersource.electric_buffer_size)
		flow.power_flow.power_label.caption =
			format_power(powersource.energy) .. " / " .. format_power(powersource.electric_buffer_size)
		flow.status_label.caption = powersource.energy < powersource.electric_buffer_size * 0.9
			and {"gui-logistic-memory-unit.low-power"}
			or {"gui-logistic-memory-unit.working"}
	else
		flow.status_label.caption = {"gui-logistic-memory-unit.no-power"}
	end
end

script.on_event(defines.events.on_gui_opened, function(event)
	if event.gui_type ~= defines.gui_type.entity then return end
	local entity = event.entity
	if not entity or not VARIANTS[entity.name] then return end

	local player = game.get_player(event.player_index)
	local existing = player.gui.relative.logistic_memory_unit_gui
	if existing then existing.destroy() end

	local frame = player.gui.relative.add{
		type = "frame",
		name = "logistic_memory_unit_gui",
		caption = {"entity-name." .. entity.name},
		direction = "vertical",
		anchor = {
			gui = defines.relative_gui_type.container_gui,
			position = defines.relative_gui_position.right,
		},
	}
	frame.style.width = 300
	frame.tags = {unit_number = entity.unit_number}

	local content_frame = frame.add{
		type = "frame", name = "content_frame", direction = "vertical",
		style = "inside_shallow_frame_with_padding",
	}
	local flow = content_frame.add{type = "flow", name = "content_flow", direction = "vertical"}
	flow.style.vertical_spacing = 8

	local stored_flow = flow.add{type = "flow", name = "stored_flow", direction = "horizontal"}
	stored_flow.style.vertical_align = "center"
	local sprite = stored_flow.add{type = "sprite", name = "stored_sprite"}
	sprite.resize_to_sprite = false
	sprite.style.size = {32, 32}
	stored_flow.add{type = "label", name = "stored_label"}

	flow.add{type = "label", name = "split_label"}
	flow.add{type = "label", name = "empty_label", caption = {"gui-logistic-memory-unit.empty"}}

	local io_flow = flow.add{type = "flow", name = "io_flow", direction = "horizontal"}
	local insert = io_flow.add{
		type = "sprite-button", name = "lmu_bulk_insert", style = "inventory_slot",
		sprite = "lmu-bulk-insert", tooltip = {"gui-logistic-memory-unit.bulk-insert"},
	}
	insert.tags = {unit_number = entity.unit_number}
	local extract = io_flow.add{
		type = "sprite-button", name = "lmu_bulk_extract", style = "inventory_slot",
		sprite = "lmu-bulk-extract", tooltip = {"gui-logistic-memory-unit.bulk-extract"},
	}
	extract.tags = {unit_number = entity.unit_number}

	flow.add{type = "label", name = "status_label"}
	local power_flow = flow.add{type = "flow", name = "power_flow", direction = "horizontal"}
	power_flow.style.vertical_align = "center"
	power_flow.add{type = "label", name = "power_label"}.style.right_margin = 4
	power_flow.add{
		type = "progressbar", name = "power_bar", style = "electric_satisfaction_progressbar",
	}.style.width = 100

	update_gui(frame)
end)

script.on_event(defines.events.on_gui_closed, function(event)
	local player = game.get_player(event.player_index)
	local frame = player.gui.relative.logistic_memory_unit_gui
	if frame then frame.destroy() end
end)

script.on_nth_tick(6, function()
	for _, player in pairs(game.connected_players) do
		local frame = player.gui.relative.logistic_memory_unit_gui
		if frame then update_gui(frame) end
	end
end)

local function bulk_io(event, element)
	local player = game.get_player(event.player_index)
	if player.controller_type == defines.controllers.remote then return end
	local player_inventory = player.get_main_inventory()
	if not player_inventory then return end

	local unit_data = storage.units[element.tags.unit_number]
	if not unit_data then return end

	local item = unit_data.item
	if not item then
		-- Nothing chosen yet: adopt whatever is in the cursor, the way deep-storage-unit primes a unit.
		local stack = player.cursor_stack
		if not (stack and stack.valid_for_read) then
			player.create_local_flying_text{text = {"gui-logistic-memory-unit.no-item"}, create_at_cursor = true}
			return
		end
		if prototypes.item[stack.name].get_spoil_ticks() ~= 0 then
			player.create_local_flying_text{text = {"gui-logistic-memory-unit.no-spoilables"}, create_at_cursor = true}
			return
		end
		item = stack.name
		unit_data.item = item
		unit_data.quality = stack.quality.name
		unit_data.stack_size = stack.prototype.stack_size
		unit_data.comfortable =
			math.floor(unit_data.stack_size * #unit_data.inventory * unit_data.comfortable_fraction)
		filters.set_filters(unit_data)
	end

	local quality = unit_data.quality
	-- Right-click moves as much as the whole inventory could hold, left-click one stack. Same convention
	-- as deep-storage-unit, so muscle memory carries over.
	local count = (event.button == defines.mouse_button_type.right)
		and unit_data.stack_size * #player_inventory
		or unit_data.stack_size

	if element.name == "lmu_bulk_insert" then
		unit_data.count = unit_data.count + player_inventory.remove{name = item, count = count, quality = quality}
	else
		local visible = unit_data.inventory.get_item_count{name = item, quality = quality}
		local available = unit_data.count + visible
		if available < count then count = available end
		if count == 0 then return end

		local inserted = player_inventory.insert{name = item, count = count, quality = quality}
		unit_data.count = unit_data.count - inserted
		if unit_data.count < 0 then
			-- Took more than deep storage held, so the remainder comes out of the visible buffer.
			unit_data.inventory.remove{name = item, count = -unit_data.count, quality = quality}
			unit_data.count = 0
		end
	end
end

script.on_event(defines.events.on_gui_click, function(event)
	local element = event.element
	if not element.valid or not element.tags or not element.tags.unit_number then return end

	if element.name == "lmu_bulk_insert" or element.name == "lmu_bulk_extract" then
		bulk_io(event, element)
		local frame = game.get_player(event.player_index).gui.relative.logistic_memory_unit_gui
		if frame then update_gui(frame) end
	end
end)
