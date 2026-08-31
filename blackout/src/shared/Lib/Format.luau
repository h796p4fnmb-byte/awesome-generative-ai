--!strict
--- Display formatting. Every number a player reads goes through here so the
--- HUD, shop, stash and kill feed all speak the same language.
local Format = {}

--- 1234567 -> "1,234,567"
function Format.comma(value: number): string
	local text = tostring(math.floor(math.abs(value) + 0.5))
	local formatted = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	formatted = formatted:gsub("^,", "")
	return (value < 0 and "-" or "") .. formatted
end

--- 1234567 -> "$1.23M". Used where space is tight (loot tags, kill feed).
function Format.money(value: number): string
	local sign = value < 0 and "-" or ""
	local amount = math.abs(value)
	if amount >= 1e9 then
		return `{sign}${string.format("%.2f", amount / 1e9)}B`
	elseif amount >= 1e6 then
		return `{sign}${string.format("%.2f", amount / 1e6)}M`
	elseif amount >= 10000 then
		return `{sign}${string.format("%.1f", amount / 1000)}K`
	end
	return `{sign}${Format.comma(amount)}`
end

--- Full precision with separators, for the wallet and bank screens.
function Format.moneyExact(value: number): string
	return `${Format.comma(value)}`
end

--- 95 -> "1:35"
function Format.clock(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

--- 3725 -> "1h 2m"
function Format.duration(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	if seconds >= 3600 then
		return `{seconds // 3600}h {(seconds % 3600) // 60}m`
	elseif seconds >= 60 then
		return `{seconds // 60}m {seconds % 60}s`
	end
	return `{seconds}s`
end

--- 12.5 -> "12.5 kg"
function Format.weight(kilograms: number): string
	return `{string.format("%.1f", kilograms)} kg`
end

--- 0.42 -> "42%"
function Format.percent(fraction: number, decimals: number?): string
	return `{string.format(`%.{decimals or 0}f`, fraction * 100)}%`
end

--- Truncates with an ellipsis so long player or item names cannot break layout.
--- Measured in characters, not bytes: Roblox display names are UTF-8, and a
--- byte-wise cut would slice a multi-byte name mid-codepoint and render as
--- mojibake in the kill feed.
function Format.truncate(text: string, maxLength: number): string
	local length = utf8.len(text)
	if not length then
		-- Not valid UTF-8; fall back to bytes rather than erroring on a name.
		if #text <= maxLength then
			return text
		end
		return text:sub(1, math.max(1, maxLength - 1)) .. "\u{2026}"
	end

	if length <= maxLength then
		return text
	end

	local keep = math.max(1, maxLength - 1)
	local lastByte = (utf8.offset(text, keep + 1) or (#text + 1)) - 1
	return text:sub(1, lastByte) .. "\u{2026}"
end

return Format
