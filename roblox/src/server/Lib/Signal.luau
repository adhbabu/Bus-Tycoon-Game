--!strict
-- Küçük sinyal: sistemler birbirini döngüsel require etmeden olay yayar (ör. PlayerData.loaded).
-- Dinleyiciler task.spawn ile hemen çalışır: biri hata verirse diğerleri etkilenmez, sıra korunur.

export type Connection = {
	disconnect: () -> (),
}

export type Signal<T...> = {
	connect: (handler: (T...) -> ()) -> Connection,
	fire: (T...) -> (),
}

local Signal = {}

function Signal.new<T...>(): Signal<T...>
	local handlers: { (T...) -> () } = {}

	local function connect(handler: (T...) -> ()): Connection
		table.insert(handlers, handler)
		return {
			disconnect = function()
				local index = table.find(handlers, handler)
				if index then
					table.remove(handlers, index)
				end
			end,
		}
	end

	local function fire(...: T...)
		-- kopya: dinleyici çalışırken listeyi değiştirebilir
		for _, handler in table.clone(handlers) do
			task.spawn(handler, ...)
		end
	end

	return { connect = connect, fire = fire }
end

return Signal
