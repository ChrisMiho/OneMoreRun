-- Crops the scenes share. Not a scene itself.

local Crop = {}

-- The rect round every frame or region given: { left, bottom, width, height }.
function Crop.Union(...)
	local left, bottom, right, top = math.huge, math.huge, -math.huge, -math.huge
	for i = 1, select("#", ...) do
		local l, b, w, h = select(i, ...):Rect()
		left, bottom = math.min(left, l), math.min(bottom, b)
		right, top = math.max(right, l + w), math.max(top, b + h)
	end
	return { left, bottom, right - left, top - bottom }
end

return Crop
