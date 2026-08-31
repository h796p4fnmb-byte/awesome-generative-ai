--!strict
--[[
	Signal — a minimal, allocation-light event object.

	Roblox BindableEvents deep-copy their arguments, which breaks tables and
	instances passed between systems, so every internal event in BLACKOUT uses
	this instead.
]]

export type Connection = {
	Connected: boolean,
	Disconnect: (self: Connection) -> (),
}

local Connection = {}
Connection.__index = Connection

function Connection.new(signal, fn)
	return setmetatable({
		Connected = true,
		_signal = signal,
		_fn = fn,
		_next = nil,
	}, Connection)
end

function Connection:Disconnect()
	if not self.Connected then
		return
	end
	self.Connected = false

	local signal = self._signal
	if signal._head == self then
		signal._head = self._next
	else
		local prev = signal._head
		while prev and prev._next ~= self do
			prev = prev._next
		end
		if prev then
			prev._next = self._next
		end
	end
end

local Signal = {}
Signal.__index = Signal

function Signal.new()
	return setmetatable({ _head = nil }, Signal)
end

--- Connects `fn`, called every time the signal fires.
function Signal:Connect(fn: (...any) -> ())
	local connection = Connection.new(self, fn)
	connection._next = self._head
	self._head = connection
	return connection
end

--- Connects `fn` for exactly one fire, then disconnects.
function Signal:Once(fn: (...any) -> ())
	local connection
	connection = self:Connect(function(...)
		connection:Disconnect()
		fn(...)
	end)
	return connection
end

--- Fires every listener on its own coroutine so one erroring listener cannot
--- stop the others or the caller.
function Signal:Fire(...: any)
	local connection = self._head
	while connection do
		if connection.Connected then
			task.spawn(connection._fn, ...)
		end
		connection = connection._next
	end
end

--- Yields the calling thread until the next fire, returning its arguments.
function Signal:Wait(): ...any
	local thread = coroutine.running()
	local connection
	connection = self:Connect(function(...)
		connection:Disconnect()
		task.spawn(thread, ...)
	end)
	return coroutine.yield()
end

function Signal:DisconnectAll()
	local connection = self._head
	while connection do
		connection.Connected = false
		connection = connection._next
	end
	self._head = nil
end

Signal.Destroy = Signal.DisconnectAll

export type Signal = typeof(Signal.new())

return Signal
