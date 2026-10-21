--!strict
export type Connection = {
	Connected: boolean,
	Disconnect: (self: Connection) -> (),
}

export type Signal<T...> = {
	Connect: (self: Signal<T...>, fn: (T...) -> ()) -> Connection,
	Once: (self: Signal<T...>, fn: (T...) -> ()) -> Connection,
	Wait: (self: Signal<T...>) -> T...,
	Fire: (self: Signal<T...>, T...) -> (),
	DisconnectAll: (self: Signal<T...>) -> (),
}

local Signal = {}

function Signal.new<T...>(): Signal<T...>
	local handlers: { { conn: Connection, fn: (T...) -> () } } = {}
	local self = {} :: Signal<T...>

	function self:Connect(fn: (T...) -> ()): Connection
		local conn = { Connected = true } :: Connection
		local entry = { conn = conn, fn = fn }
		function conn:Disconnect()
			if not conn.Connected then return end
			conn.Connected = false
			local i = table.find(handlers, entry)
			if i then table.remove(handlers, i) end
		end
		table.insert(handlers, entry)
		return conn
	end

	function self:Once(fn: (T...) -> ()): Connection
		local conn: Connection
		conn = self:Connect(function(...: T...)
			conn:Disconnect()
			fn(...)
		end)
		return conn
	end

	function self:Fire(...: T...)
		for _, entry in table.clone(handlers) do
			if entry.conn.Connected then
				task.spawn(entry.fn, ...)
			end
		end
	end

	function self:Wait(): T...
		local thread = coroutine.running()
		self:Once(function(...: T...)
			task.spawn(thread, ...)
		end)
		return coroutine.yield()
	end

	function self:DisconnectAll()
		for _, entry in table.clone(handlers) do
			entry.conn:Disconnect()
		end
	end

	return self
end

return Signal