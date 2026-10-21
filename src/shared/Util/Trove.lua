--!strict
export type Trove = {
	Add: <T>(self: Trove, item: T) -> T,
	Connect: (self: Trove, signal: any, fn: (...any) -> ()) -> any,
	Clean: (self: Trove) -> (),
}

local function cleanup(item: any)
	local t = typeof(item)
	if t == "Instance" then
		item:Destroy()
	elseif t == "RBXScriptConnection" then
		item:Disconnect()
	elseif t == "function" then
		item()
	elseif t == "thread" then
		pcall(task.cancel, item)
	elseif t == "table" then
		if typeof(item.Destroy) == "function" then
			item:Destroy()
		elseif typeof(item.Disconnect) == "function" then
			item:Disconnect()
		elseif typeof(item.Clean) == "function" then
			item:Clean()
		end
	end
end

local Trove = {}

function Trove.new(): Trove
	local items: { any } = {}
	local self = {} :: Trove

	function self:Add<T>(item: T): T
		table.insert(items, item)
		return item
	end

	function self:Connect(signal: any, fn: (...any) -> ()): any
		return self:Add(signal:Connect(fn))
	end

	function self:Clean()
		for i = #items, 1, -1 do
			cleanup(items[i])
			items[i] = nil
		end
	end

	return self
end

return Trove