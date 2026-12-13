--!strict
-- Panel yönlendirici: paneller birbirini (ve Hud'u) require etmeden açabilsin diye. Hud açılışta kendi
-- aç/kapat işlevlerini buraya bağlar; aynı anda tek panel açıktır.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Types"))

export type Panel = {
	id: string,
	title: string,
	icon: string,
	-- içerik çerçevesine bir kez kurulur (ilk açılışta)
	build: (content: Frame) -> (),
	-- açıkken her durum değişiminde ve açılışta çağrılır
	refresh: (state: Types.PlayerState?) -> (),
	onOpen: (arg: string?) -> (),
	onClose: () -> (),
}

local Router = {}

local openHandler: ((id: string, arg: string?) -> ())? = nil
local closeHandler: (() -> ())? = nil
local titleHandler: ((title: string) -> ())? = nil
local currentId: string? = nil

--- Yalnız Hud çağırır.
function Router.bind(open: (id: string, arg: string?) -> (), close: () -> (), setTitle: (title: string) -> ())
	openHandler = open
	closeHandler = close
	titleHandler = setTitle
end

--- Hud, açık paneli değiştirince bildirir.
function Router.setCurrent(id: string?)
	currentId = id
end

function Router.current(): string?
	return currentId
end

function Router.open(id: string, arg: string?)
	local handler = openHandler
	if handler then
		handler(id, arg)
	end
end

function Router.close()
	local handler = closeHandler
	if handler then
		handler()
	end
end

--- Açık panelin başlığını değiştirir (ör. "Yeni hat" adımı).
function Router.setTitle(title: string)
	local handler = titleHandler
	if handler then
		handler(title)
	end
end

return Router
