--!strict
-- Etkin haritanın oyun kuralları: şehir sunucusunda Config'in kendisi, dünya sunucusunda şehirlerarası değerler
-- (Config.forMap). Ekonomi, filo planı, yolcu gelişi ve durak yükseltmesi bunu okur; istemci de aynı sayıları görür.

local City = require(script.Parent.City)
local Config = require(script.Parent.Config)

return Config.forMap(City.KIND)
