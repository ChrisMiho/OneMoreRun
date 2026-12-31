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

-- Lowers the crop's foot until no text shown under root is cut through by it: a
-- line the foot crosses is taken in whole. `pad` is the shot's: the margin shows
-- the world round the crop too, so the picture's foot is that far lower.
-- Returns the crop.
function Crop.Foot(world, crop, root, pad)
	pad = pad or 0
	local left, right = crop[1] - pad, crop[1] + crop[3] + pad
	local top = crop[2] + crop[4]
	local moved = true
	while moved do
		moved = false
		local foot = crop[2] - pad
		world:Find(function(obj)
			if obj._kind == "FontString" and obj._text and obj._text ~= "" then
				local l, b, w, h = obj:Rect()
				if l and l < right and l + w > left and b < foot - 1e-6 and b + h > foot + 1e-6 then
					crop[2], foot, moved = b + pad, b, true
				end
			end
			return false
		end, root)
		crop[4] = top - crop[2]
	end
	return crop
end

return Crop
