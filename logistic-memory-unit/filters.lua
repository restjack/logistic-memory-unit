-- The two filters a unit with a known item must carry. Its own file because both control.lua (item found
-- in the chest, or carried by a packed unit) and gui.lua (item chosen with the insert button) choose items.

local filters = {}

-- A storage unit must also set its logistic storage filter, not just its inventory slots. Without it the
-- network sees a storage chest with no filter - a catch-all - and keeps routing foreign items here; the
-- slot filters then reject every such delivery and the network retries it, tick after tick. The cost lands
-- in the engine's entity update rather than in script time, so it hides from the usual mod profiling.
-- Only storage containers have this filter, hence the mode check.
--
-- Called on every pass, not only when the item is chosen: a player can clear or change the filter by hand,
-- and pasting settings or a blueprint over the unit changes it too. A unit never changes item, so any other
-- filter could only bring back the rejected deliveries.
function filters.set_storage_filter(unit_data)
	local entity = unit_data.entity
	if entity.prototype.logistic_mode ~= "storage" then return end

	local quality = unit_data.quality or "normal"
	local current = entity.storage_filter
	if current then
		-- The read type allows a name or a prototype for both fields.
		local name, current_quality = current.name, current.quality or "normal"
		if type(name) ~= "string" then name = name.name end
		if type(current_quality) ~= "string" then current_quality = current_quality.name end
		if name == unit_data.item and current_quality == quality then return end
	end
	entity.storage_filter = {name = unit_data.item, quality = quality}
end

function filters.set_filters(unit_data)
	local inventory = unit_data.inventory
	local filter = {name = unit_data.item, quality = unit_data.quality}
	for i = 1, #inventory do
		inventory.set_filter(i, filter)
	end
	filters.set_storage_filter(unit_data)
end

return filters
