--!strict
--[[
	RateLimiter — token buckets keyed by (player, route).

	Every inbound remote passes through one of these. An exploiter spamming a
	route gets its own bucket drained and is dropped without touching game
	state, and repeat offenders are reported to AntiCheatService.
]]

local RateLimiter = {}
RateLimiter.__index = RateLimiter

export type Bucket = { tokens: number, updated: number }

--- `rate` tokens per second, up to `burst` banked.
function RateLimiter.new(rate: number, burst: number?)
	return setmetatable({
		rate = rate,
		burst = burst or rate,
		_buckets = {} :: { [any]: Bucket },
		_violations = {} :: { [any]: number },
	}, RateLimiter)
end

--- Consumes one token for `key`. Returns false when the caller is over budget.
function RateLimiter:Check(key: any): boolean
	local now = os.clock()
	local bucket = self._buckets[key]
	if not bucket then
		bucket = { tokens = self.burst, updated = now }
		self._buckets[key] = bucket
	end

	bucket.tokens = math.min(self.burst, bucket.tokens + (now - bucket.updated) * self.rate)
	bucket.updated = now

	if bucket.tokens < 1 then
		self._violations[key] = (self._violations[key] or 0) + 1
		return false
	end

	bucket.tokens -= 1
	return true
end

--- How many times `key` has been refused. AntiCheatService reads this.
function RateLimiter:Violations(key: any): number
	return self._violations[key] or 0
end

function RateLimiter:Reset(key: any)
	self._buckets[key] = nil
	self._violations[key] = nil
end

return RateLimiter
