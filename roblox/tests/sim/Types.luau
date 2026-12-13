--!nocheck
-- Sahte Roblox veri türleri (deneme için): Vector3, Vector2, CFrame, Color3, UDim/UDim2, Enum, Random ve küçük kayıt
-- türleri. Roblox'takiyle aynı adlar ve aynı matematik; nesneler düz tablodur, türü metatablodaki __type söyler.

local builtinTypeof = typeof

local Types = {}

--- typeof: sahte türlerde __type alanını, diğerlerinde Luau'nun kendi sonucunu verir.
function Types.typeof(value: any): string
	if type(value) == "table" then
		local meta = getmetatable(value)
		if type(meta) == "table" then
			local name = rawget(meta, "__type")
			if name then
				return name
			end
		end
	end
	return builtinTypeof(value)
end

-- ---------------------------------------------------------------- Vector3
local V3 = { __type = "Vector3" }
local V3methods = {}

local function vec3(x, y, z)
	return setmetatable({ X = x or 0, Y = y or 0, Z = z or 0 }, V3)
end

V3.__index = function(self, key)
	local method = V3methods[key]
	if method then
		return method
	end
	if key == "Magnitude" then
		return math.sqrt(self.X * self.X + self.Y * self.Y + self.Z * self.Z)
	elseif key == "Unit" then
		local m = math.sqrt(self.X * self.X + self.Y * self.Y + self.Z * self.Z)
		return vec3(self.X / m, self.Y / m, self.Z / m)
	elseif key == "x" then
		return self.X
	elseif key == "y" then
		return self.Y
	elseif key == "z" then
		return self.Z
	end
	return nil
end
V3.__add = function(a, b)
	return vec3(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
end
V3.__sub = function(a, b)
	return vec3(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
end
V3.__mul = function(a, b)
	if type(a) == "number" then
		return vec3(a * b.X, a * b.Y, a * b.Z)
	elseif type(b) == "number" then
		return vec3(a.X * b, a.Y * b, a.Z * b)
	end
	return vec3(a.X * b.X, a.Y * b.Y, a.Z * b.Z)
end
V3.__div = function(a, b)
	if type(a) == "number" then
		return vec3(a / b.X, a / b.Y, a / b.Z)
	elseif type(b) == "number" then
		return vec3(a.X / b, a.Y / b, a.Z / b)
	end
	return vec3(a.X / b.X, a.Y / b.Y, a.Z / b.Z)
end
V3.__unm = function(a)
	return vec3(-a.X, -a.Y, -a.Z)
end
V3.__eq = function(a, b)
	return a.X == b.X and a.Y == b.Y and a.Z == b.Z
end
V3.__tostring = function(a)
	return string.format("%g, %g, %g", a.X, a.Y, a.Z)
end

function V3methods.Dot(a, b)
	return a.X * b.X + a.Y * b.Y + a.Z * b.Z
end
function V3methods.Cross(a, b)
	return vec3(a.Y * b.Z - a.Z * b.Y, a.Z * b.X - a.X * b.Z, a.X * b.Y - a.Y * b.X)
end
function V3methods.Lerp(a, b, t)
	return vec3(a.X + (b.X - a.X) * t, a.Y + (b.Y - a.Y) * t, a.Z + (b.Z - a.Z) * t)
end
function V3methods.FuzzyEq(a, b, epsilon)
	local eps = epsilon or 1e-5
	return math.abs(a.X - b.X) <= eps and math.abs(a.Y - b.Y) <= eps and math.abs(a.Z - b.Z) <= eps
end
function V3methods.Min(a, b)
	return vec3(math.min(a.X, b.X), math.min(a.Y, b.Y), math.min(a.Z, b.Z))
end
function V3methods.Max(a, b)
	return vec3(math.max(a.X, b.X), math.max(a.Y, b.Y), math.max(a.Z, b.Z))
end
function V3methods.Abs(a)
	return vec3(math.abs(a.X), math.abs(a.Y), math.abs(a.Z))
end
function V3methods.Floor(a)
	return vec3(math.floor(a.X), math.floor(a.Y), math.floor(a.Z))
end
function V3methods.Ceil(a)
	return vec3(math.ceil(a.X), math.ceil(a.Y), math.ceil(a.Z))
end
function V3methods.Sign(a)
	return vec3(math.sign(a.X), math.sign(a.Y), math.sign(a.Z))
end
function V3methods.Angle(a, b)
	local ma = math.sqrt(a.X * a.X + a.Y * a.Y + a.Z * a.Z)
	local mb = math.sqrt(b.X * b.X + b.Y * b.Y + b.Z * b.Z)
	if ma == 0 or mb == 0 then
		return 0
	end
	return math.acos(math.clamp((a.X * b.X + a.Y * b.Y + a.Z * b.Z) / (ma * mb), -1, 1))
end

local Vector3 = {
	new = function(x, y, z)
		return vec3(x, y, z)
	end,
	zero = vec3(0, 0, 0),
	one = vec3(1, 1, 1),
	xAxis = vec3(1, 0, 0),
	yAxis = vec3(0, 1, 0),
	zAxis = vec3(0, 0, 1),
}
function Vector3.FromNormalId(normal)
	local name = if type(normal) == "table" then normal.Name else tostring(normal)
	if name == "Right" then
		return vec3(1, 0, 0)
	elseif name == "Left" then
		return vec3(-1, 0, 0)
	elseif name == "Top" then
		return vec3(0, 1, 0)
	elseif name == "Bottom" then
		return vec3(0, -1, 0)
	elseif name == "Back" then
		return vec3(0, 0, 1)
	end
	return vec3(0, 0, -1)
end
Types.Vector3 = Vector3
Types.vec3 = vec3
Types.V3 = V3

-- ---------------------------------------------------------------- Vector2
local V2 = { __type = "Vector2" }
local V2methods = {}

local function vec2(x, y)
	return setmetatable({ X = x or 0, Y = y or 0 }, V2)
end

V2.__index = function(self, key)
	local method = V2methods[key]
	if method then
		return method
	end
	if key == "Magnitude" then
		return math.sqrt(self.X * self.X + self.Y * self.Y)
	elseif key == "Unit" then
		local m = math.sqrt(self.X * self.X + self.Y * self.Y)
		return vec2(self.X / m, self.Y / m)
	elseif key == "x" then
		return self.X
	elseif key == "y" then
		return self.Y
	end
	return nil
end
V2.__add = function(a, b)
	return vec2(a.X + b.X, a.Y + b.Y)
end
V2.__sub = function(a, b)
	return vec2(a.X - b.X, a.Y - b.Y)
end
V2.__mul = function(a, b)
	if type(a) == "number" then
		return vec2(a * b.X, a * b.Y)
	elseif type(b) == "number" then
		return vec2(a.X * b, a.Y * b)
	end
	return vec2(a.X * b.X, a.Y * b.Y)
end
V2.__div = function(a, b)
	if type(a) == "number" then
		return vec2(a / b.X, a / b.Y)
	elseif type(b) == "number" then
		return vec2(a.X / b, a.Y / b)
	end
	return vec2(a.X / b.X, a.Y / b.Y)
end
V2.__unm = function(a)
	return vec2(-a.X, -a.Y)
end
V2.__eq = function(a, b)
	return a.X == b.X and a.Y == b.Y
end
V2.__tostring = function(a)
	return string.format("%g, %g", a.X, a.Y)
end
function V2methods.Dot(a, b)
	return a.X * b.X + a.Y * b.Y
end
function V2methods.Cross(a, b)
	return a.X * b.Y - a.Y * b.X
end
function V2methods.Lerp(a, b, t)
	return vec2(a.X + (b.X - a.X) * t, a.Y + (b.Y - a.Y) * t)
end
function V2methods.Min(a, b)
	return vec2(math.min(a.X, b.X), math.min(a.Y, b.Y))
end
function V2methods.Max(a, b)
	return vec2(math.max(a.X, b.X), math.max(a.Y, b.Y))
end
function V2methods.Abs(a)
	return vec2(math.abs(a.X), math.abs(a.Y))
end
function V2methods.Floor(a)
	return vec2(math.floor(a.X), math.floor(a.Y))
end
function V2methods.Ceil(a)
	return vec2(math.ceil(a.X), math.ceil(a.Y))
end
function V2methods.FuzzyEq(a, b, epsilon)
	local eps = epsilon or 1e-5
	return math.abs(a.X - b.X) <= eps and math.abs(a.Y - b.Y) <= eps
end

Types.Vector2 = {
	new = function(x, y)
		return vec2(x, y)
	end,
	zero = vec2(0, 0),
	one = vec2(1, 1),
	xAxis = vec2(1, 0),
	yAxis = vec2(0, 1),
}
Types.vec2 = vec2

-- ---------------------------------------------------------------- CFrame
-- Konum (X, Y, Z) + dönüş matrisi (satır-sütun: r00..r22). Sütunlar: sağ, yukarı, geri (bakış yönünün tersi).
local CF = { __type = "CFrame" }
local CFmethods = {}

local function cframe(x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22)
	return setmetatable({
		X = x,
		Y = y,
		Z = z,
		r00 = r00,
		r01 = r01,
		r02 = r02,
		r10 = r10,
		r11 = r11,
		r12 = r12,
		r20 = r20,
		r21 = r21,
		r22 = r22,
	}, CF)
end

local IDENTITY = cframe(0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1)

CF.__index = function(self, key)
	local method = CFmethods[key]
	if method then
		return method
	end
	if key == "Position" or key == "p" then
		return vec3(self.X, self.Y, self.Z)
	elseif key == "LookVector" or key == "lookVector" then
		return vec3(-self.r02, -self.r12, -self.r22)
	elseif key == "RightVector" or key == "XVector" then
		return vec3(self.r00, self.r10, self.r20)
	elseif key == "UpVector" or key == "YVector" then
		return vec3(self.r01, self.r11, self.r21)
	elseif key == "ZVector" then
		return vec3(self.r02, self.r12, self.r22)
	elseif key == "Rotation" then
		return cframe(0, 0, 0, self.r00, self.r01, self.r02, self.r10, self.r11, self.r12, self.r20, self.r21, self.r22)
	end
	return nil
end

CF.__mul = function(a, b)
	local meta = getmetatable(b)
	if meta == CF then
		return cframe(
			a.X + a.r00 * b.X + a.r01 * b.Y + a.r02 * b.Z,
			a.Y + a.r10 * b.X + a.r11 * b.Y + a.r12 * b.Z,
			a.Z + a.r20 * b.X + a.r21 * b.Y + a.r22 * b.Z,
			a.r00 * b.r00 + a.r01 * b.r10 + a.r02 * b.r20,
			a.r00 * b.r01 + a.r01 * b.r11 + a.r02 * b.r21,
			a.r00 * b.r02 + a.r01 * b.r12 + a.r02 * b.r22,
			a.r10 * b.r00 + a.r11 * b.r10 + a.r12 * b.r20,
			a.r10 * b.r01 + a.r11 * b.r11 + a.r12 * b.r21,
			a.r10 * b.r02 + a.r11 * b.r12 + a.r12 * b.r22,
			a.r20 * b.r00 + a.r21 * b.r10 + a.r22 * b.r20,
			a.r20 * b.r01 + a.r21 * b.r11 + a.r22 * b.r21,
			a.r20 * b.r02 + a.r21 * b.r12 + a.r22 * b.r22
		)
	elseif meta == V3 then
		return vec3(
			a.X + a.r00 * b.X + a.r01 * b.Y + a.r02 * b.Z,
			a.Y + a.r10 * b.X + a.r11 * b.Y + a.r12 * b.Z,
			a.Z + a.r20 * b.X + a.r21 * b.Y + a.r22 * b.Z
		)
	end
	error("CFrame yalnız CFrame ya da Vector3 ile çarpılır", 2)
end
CF.__add = function(a, v)
	return cframe(a.X + v.X, a.Y + v.Y, a.Z + v.Z, a.r00, a.r01, a.r02, a.r10, a.r11, a.r12, a.r20, a.r21, a.r22)
end
CF.__sub = function(a, v)
	return cframe(a.X - v.X, a.Y - v.Y, a.Z - v.Z, a.r00, a.r01, a.r02, a.r10, a.r11, a.r12, a.r20, a.r21, a.r22)
end
CF.__eq = function(a, b)
	return a.X == b.X
		and a.Y == b.Y
		and a.Z == b.Z
		and a.r00 == b.r00
		and a.r01 == b.r01
		and a.r02 == b.r02
		and a.r10 == b.r10
		and a.r11 == b.r11
		and a.r12 == b.r12
		and a.r20 == b.r20
		and a.r21 == b.r21
		and a.r22 == b.r22
end
CF.__tostring = function(a)
	return string.format(
		"%g, %g, %g, %g, %g, %g, %g, %g, %g, %g, %g, %g",
		a.X,
		a.Y,
		a.Z,
		a.r00,
		a.r01,
		a.r02,
		a.r10,
		a.r11,
		a.r12,
		a.r20,
		a.r21,
		a.r22
	)
end

-- bakış yönü ve yukarı vektöründen çerçeve
local function lookAlong(px, py, pz, dx, dy, dz, up)
	local length = math.sqrt(dx * dx + dy * dy + dz * dz)
	if length < 1e-12 then
		return cframe(px, py, pz, 1, 0, 0, 0, 1, 0, 0, 0, 1)
	end
	local lx, ly, lz = dx / length, dy / length, dz / length
	local ux, uy, uz = 0, 1, 0
	if up then
		ux, uy, uz = up.X, up.Y, up.Z
	end
	-- sağ = bakış × yukarı
	local rx, ry, rz = ly * uz - lz * uy, lz * ux - lx * uz, lx * uy - ly * ux
	local rm = math.sqrt(rx * rx + ry * ry + rz * rz)
	if rm < 1e-8 then
		-- bakış yukarıyla aynı doğrultuda: sağ için sabit bir eksen
		rx, ry, rz = 1, 0, 0
		rm = 1
	end
	rx, ry, rz = rx / rm, ry / rm, rz / rm
	-- yeni yukarı = sağ × bakış
	local vx, vy, vz = ry * lz - rz * ly, rz * lx - rx * lz, rx * ly - ry * lx
	return cframe(px, py, pz, rx, vx, -lx, ry, vy, -ly, rz, vz, -lz)
end

local function fromAxisAngle(axis, angle)
	local m = math.sqrt(axis.X * axis.X + axis.Y * axis.Y + axis.Z * axis.Z)
	if m < 1e-12 then
		return IDENTITY
	end
	local x, y, z = axis.X / m, axis.Y / m, axis.Z / m
	local c, s = math.cos(angle), math.sin(angle)
	local t = 1 - c
	return cframe(
		0,
		0,
		0,
		t * x * x + c,
		t * x * y - s * z,
		t * x * z + s * y,
		t * x * y + s * z,
		t * y * y + c,
		t * y * z - s * x,
		t * x * z - s * y,
		t * y * z + s * x,
		t * z * z + c
	)
end

-- Rx · Ry · Rz
local function angles(rx, ry, rz)
	local sx, cx = math.sin(rx or 0), math.cos(rx or 0)
	local sy, cy = math.sin(ry or 0), math.cos(ry or 0)
	local sz, cz = math.sin(rz or 0), math.cos(rz or 0)
	return cframe(
		0,
		0,
		0,
		cy * cz,
		-cy * sz,
		sy,
		sx * sy * cz + cx * sz,
		-sx * sy * sz + cx * cz,
		-sx * cy,
		-cx * sy * cz + sx * sz,
		cx * sy * sz + sx * cz,
		cx * cy
	)
end

-- Ry · Rx · Rz
local function orientation(rx, ry, rz)
	local sx, cx = math.sin(rx or 0), math.cos(rx or 0)
	local sy, cy = math.sin(ry or 0), math.cos(ry or 0)
	local sz, cz = math.sin(rz or 0), math.cos(rz or 0)
	return cframe(
		0,
		0,
		0,
		cy * cz + sy * sx * sz,
		-cy * sz + sy * sx * cz,
		sy * cx,
		cx * sz,
		cx * cz,
		-sx,
		-sy * cz + cy * sx * sz,
		sy * sz + cy * sx * cz,
		cy * cx
	)
end

local CFrame = { identity = IDENTITY }

function CFrame.new(...)
	local count = select("#", ...)
	if count == 0 then
		return IDENTITY
	end
	local a, b = ...
	if count == 1 then
		return cframe(a.X, a.Y, a.Z, 1, 0, 0, 0, 1, 0, 0, 0, 1)
	elseif count == 2 then
		return lookAlong(a.X, a.Y, a.Z, b.X - a.X, b.Y - a.Y, b.Z - a.Z, nil)
	elseif count == 3 then
		local x, y, z = ...
		return cframe(x, y, z, 1, 0, 0, 0, 1, 0, 0, 0, 1)
	elseif count == 7 then
		local x, y, z, qx, qy, qz, qw = ...
		local n = math.sqrt(qx * qx + qy * qy + qz * qz + qw * qw)
		qx, qy, qz, qw = qx / n, qy / n, qz / n, qw / n
		return cframe(
			x,
			y,
			z,
			1 - 2 * (qy * qy + qz * qz),
			2 * (qx * qy - qz * qw),
			2 * (qx * qz + qy * qw),
			2 * (qx * qy + qz * qw),
			1 - 2 * (qx * qx + qz * qz),
			2 * (qy * qz - qx * qw),
			2 * (qx * qz - qy * qw),
			2 * (qy * qz + qx * qw),
			1 - 2 * (qx * qx + qy * qy)
		)
	elseif count == 12 then
		return cframe(...)
	end
	error("CFrame.new: desteklenmeyen argüman sayısı " .. count, 2)
end

function CFrame.lookAt(at, target, up)
	return lookAlong(at.X, at.Y, at.Z, target.X - at.X, target.Y - at.Y, target.Z - at.Z, up)
end
function CFrame.lookAlong(at, direction, up)
	return lookAlong(at.X, at.Y, at.Z, direction.X, direction.Y, direction.Z, up)
end
CFrame.Angles = angles
CFrame.fromEulerAnglesXYZ = angles
CFrame.fromEulerAnglesYXZ = orientation
CFrame.fromOrientation = orientation
CFrame.fromAxisAngle = fromAxisAngle
function CFrame.fromEulerAngles(rx, ry, rz)
	return angles(rx, ry, rz)
end
function CFrame.fromMatrix(position, vx, vy, vz)
	if not vz then
		local cross = V3methods.Cross(vx, vy)
		local m = math.sqrt(cross.X * cross.X + cross.Y * cross.Y + cross.Z * cross.Z)
		vz = vec3(cross.X / m, cross.Y / m, cross.Z / m)
	end
	return cframe(position.X, position.Y, position.Z, vx.X, vy.X, vz.X, vx.Y, vy.Y, vz.Y, vx.Z, vy.Z, vz.Z)
end

function CFmethods.Inverse(a)
	return cframe(
		-(a.r00 * a.X + a.r10 * a.Y + a.r20 * a.Z),
		-(a.r01 * a.X + a.r11 * a.Y + a.r21 * a.Z),
		-(a.r02 * a.X + a.r12 * a.Y + a.r22 * a.Z),
		a.r00,
		a.r10,
		a.r20,
		a.r01,
		a.r11,
		a.r21,
		a.r02,
		a.r12,
		a.r22
	)
end
function CFmethods.ToWorldSpace(a, b)
	return a * b
end
function CFmethods.ToObjectSpace(a, b)
	return CFmethods.Inverse(a) * b
end
function CFmethods.PointToWorldSpace(a, v)
	return a * v
end
function CFmethods.PointToObjectSpace(a, v)
	local dx, dy, dz = v.X - a.X, v.Y - a.Y, v.Z - a.Z
	return vec3(
		a.r00 * dx + a.r10 * dy + a.r20 * dz,
		a.r01 * dx + a.r11 * dy + a.r21 * dz,
		a.r02 * dx + a.r12 * dy + a.r22 * dz
	)
end
function CFmethods.VectorToWorldSpace(a, v)
	return vec3(
		a.r00 * v.X + a.r01 * v.Y + a.r02 * v.Z,
		a.r10 * v.X + a.r11 * v.Y + a.r12 * v.Z,
		a.r20 * v.X + a.r21 * v.Y + a.r22 * v.Z
	)
end
function CFmethods.VectorToObjectSpace(a, v)
	return vec3(
		a.r00 * v.X + a.r10 * v.Y + a.r20 * v.Z,
		a.r01 * v.X + a.r11 * v.Y + a.r21 * v.Z,
		a.r02 * v.X + a.r12 * v.Y + a.r22 * v.Z
	)
end
function CFmethods.GetComponents(a)
	return a.X, a.Y, a.Z, a.r00, a.r01, a.r02, a.r10, a.r11, a.r12, a.r20, a.r21, a.r22
end
CFmethods.components = CFmethods.GetComponents
function CFmethods.ToOrientation(a)
	return math.asin(math.clamp(-a.r12, -1, 1)), math.atan2(a.r02, a.r22), math.atan2(a.r10, a.r11)
end
CFmethods.ToEulerAnglesYXZ = CFmethods.ToOrientation
function CFmethods.ToEulerAnglesXYZ(a)
	return math.atan2(-a.r12, a.r22), math.asin(math.clamp(a.r02, -1, 1)), math.atan2(-a.r01, a.r00)
end
function CFmethods.ToAxisAngle(a)
	local angle = math.acos(math.clamp((a.r00 + a.r11 + a.r22 - 1) / 2, -1, 1))
	local x, y, z = a.r21 - a.r12, a.r02 - a.r20, a.r10 - a.r01
	local m = math.sqrt(x * x + y * y + z * z)
	if m < 1e-8 then
		return vec3(1, 0, 0), angle
	end
	return vec3(x / m, y / m, z / m), angle
end
function CFmethods.Lerp(a, goal, t)
	local px, py, pz = a.X + (goal.X - a.X) * t, a.Y + (goal.Y - a.Y) * t, a.Z + (goal.Z - a.Z) * t
	local relative = CFmethods.Inverse(a) * goal
	local axis, angle = CFmethods.ToAxisAngle(relative)
	local source = if angle < 1e-6 then a elseif angle > math.pi - 1e-4 and t >= 0.5 then goal else a
	local turned = source
	if angle >= 1e-6 and angle <= math.pi - 1e-4 then
		turned = a * fromAxisAngle(axis, angle * t)
	end
	return cframe(
		px,
		py,
		pz,
		turned.r00,
		turned.r01,
		turned.r02,
		turned.r10,
		turned.r11,
		turned.r12,
		turned.r20,
		turned.r21,
		turned.r22
	)
end
function CFmethods.FuzzyEq(a, b, epsilon)
	local eps = epsilon or 1e-5
	for _, key in { "X", "Y", "Z", "r00", "r01", "r02", "r10", "r11", "r12", "r20", "r21", "r22" } do
		if math.abs(a[key] - b[key]) > eps then
			return false
		end
	end
	return true
end
-- Gram-Schmidt: sağ sütun birim yapılır, yukarı sütun ona dik ve birim, geri sütun ikisinin çarpımı. Motor parçaya
-- atanan CFrame'i böyle düzeltir; yapılmazsa her karede PivotTo ile çarpılan dönüşün yuvarlama hatası ikiye katlanır.
function CFmethods.Orthonormalize(a)
	local xx, xy, xz = a.r00, a.r10, a.r20
	local length = math.sqrt(xx * xx + xy * xy + xz * xz)
	if not (length > 1e-12) then
		return a
	end
	xx, xy, xz = xx / length, xy / length, xz / length
	local yx, yy, yz = a.r01, a.r11, a.r21
	local dot = xx * yx + xy * yy + xz * yz
	yx, yy, yz = yx - dot * xx, yy - dot * xy, yz - dot * xz
	length = math.sqrt(yx * yx + yy * yy + yz * yz)
	if not (length > 1e-12) then
		return a
	end
	yx, yy, yz = yx / length, yy / length, yz / length
	local zx, zy, zz = xy * yz - xz * yy, xz * yx - xx * yz, xx * yy - xy * yx
	return cframe(a.X, a.Y, a.Z, xx, yx, zx, xy, yy, zy, xz, yz, zz)
end

Types.CFrame = CFrame
Types.cframe = cframe
Types.CF = CF

-- ---------------------------------------------------------------- Color3
local C3 = { __type = "Color3" }
local C3methods = {}
C3.__index = C3methods

local function color3(r, g, b)
	return setmetatable({ R = r or 0, G = g or 0, B = b or 0 }, C3)
end
C3.__eq = function(a, b)
	return a.R == b.R and a.G == b.G and a.B == b.B
end
C3.__tostring = function(a)
	return string.format("%g, %g, %g", a.R, a.G, a.B)
end

local function fromHSV(h, s, v)
	local sector = math.floor(h * 6)
	local f = h * 6 - sector
	local p, q, t = v * (1 - s), v * (1 - f * s), v * (1 - (1 - f) * s)
	sector = sector % 6
	if sector == 0 then
		return color3(v, t, p)
	elseif sector == 1 then
		return color3(q, v, p)
	elseif sector == 2 then
		return color3(p, v, t)
	elseif sector == 3 then
		return color3(p, q, v)
	elseif sector == 4 then
		return color3(t, p, v)
	end
	return color3(v, p, q)
end

function C3methods.Lerp(a, b, t)
	return color3(a.R + (b.R - a.R) * t, a.G + (b.G - a.G) * t, a.B + (b.B - a.B) * t)
end
function C3methods.ToHSV(c)
	local max, min = math.max(c.R, c.G, c.B), math.min(c.R, c.G, c.B)
	local delta = max - min
	local h = 0
	if delta > 0 then
		if max == c.R then
			h = ((c.G - c.B) / delta) % 6
		elseif max == c.G then
			h = (c.B - c.R) / delta + 2
		else
			h = (c.R - c.G) / delta + 4
		end
		h /= 6
	end
	local s = if max == 0 then 0 else delta / max
	return h, s, max
end
function C3methods.ToHex(c)
	return string.format(
		"%02x%02x%02x",
		math.clamp(math.floor(c.R * 255 + 0.5), 0, 255),
		math.clamp(math.floor(c.G * 255 + 0.5), 0, 255),
		math.clamp(math.floor(c.B * 255 + 0.5), 0, 255)
	)
end

Types.Color3 = {
	new = function(r, g, b)
		return color3(r, g, b)
	end,
	fromRGB = function(r, g, b)
		return color3((r or 0) / 255, (g or 0) / 255, (b or 0) / 255)
	end,
	fromHSV = fromHSV,
	fromHex = function(hex)
		local text = string.gsub(hex, "#", "")
		if #text == 3 then
			text = string.rep(string.sub(text, 1, 1), 2)
				.. string.rep(string.sub(text, 2, 2), 2)
				.. string.rep(string.sub(text, 3, 3), 2)
		end
		local r = tonumber(string.sub(text, 1, 2), 16)
		local g = tonumber(string.sub(text, 3, 4), 16)
		local b = tonumber(string.sub(text, 5, 6), 16)
		if not (r and g and b) then
			error("Color3.fromHex: geçersiz renk " .. tostring(hex), 2)
		end
		return color3(r / 255, g / 255, b / 255)
	end,
}
Types.color3 = color3

-- ---------------------------------------------------------------- UDim, UDim2
local UD = { __type = "UDim" }
UD.__index = UD
local function udim(scale, offset)
	return setmetatable({ Scale = scale or 0, Offset = offset or 0 }, UD)
end
UD.__add = function(a, b)
	return udim(a.Scale + b.Scale, a.Offset + b.Offset)
end
UD.__sub = function(a, b)
	return udim(a.Scale - b.Scale, a.Offset - b.Offset)
end
UD.__eq = function(a, b)
	return a.Scale == b.Scale and a.Offset == b.Offset
end
Types.UDim = { new = udim }

local UD2 = { __type = "UDim2" }
local UD2methods = {}
UD2.__index = function(self, key)
	local method = UD2methods[key]
	if method then
		return method
	end
	if key == "Width" then
		return self.X
	elseif key == "Height" then
		return self.Y
	end
	return nil
end
local function udim2(xs, xo, ys, yo)
	return setmetatable({ X = udim(xs, xo), Y = udim(ys, yo) }, UD2)
end
UD2.__add = function(a, b)
	return udim2(a.X.Scale + b.X.Scale, a.X.Offset + b.X.Offset, a.Y.Scale + b.Y.Scale, a.Y.Offset + b.Y.Offset)
end
UD2.__sub = function(a, b)
	return udim2(a.X.Scale - b.X.Scale, a.X.Offset - b.X.Offset, a.Y.Scale - b.Y.Scale, a.Y.Offset - b.Y.Offset)
end
UD2.__eq = function(a, b)
	return a.X == b.X and a.Y == b.Y
end
function UD2methods.Lerp(a, b, t)
	return udim2(
		a.X.Scale + (b.X.Scale - a.X.Scale) * t,
		a.X.Offset + (b.X.Offset - a.X.Offset) * t,
		a.Y.Scale + (b.Y.Scale - a.Y.Scale) * t,
		a.Y.Offset + (b.Y.Offset - a.Y.Offset) * t
	)
end
Types.UDim2 = {
	new = function(a, b, c, d)
		if type(a) == "table" then
			return udim2(a.Scale, a.Offset, b.Scale, b.Offset)
		end
		return udim2(a, b, c, d)
	end,
	fromScale = function(x, y)
		return udim2(x, 0, y, 0)
	end,
	fromOffset = function(x, y)
		return udim2(0, x, 0, y)
	end,
}

-- ---------------------------------------------------------------- Enum (istenen her üye o an oluşur)
local EnumItemMeta = { __type = "EnumItem" }
EnumItemMeta.__index = EnumItemMeta
EnumItemMeta.__tostring = function(self)
	return "Enum." .. self.EnumType._name .. "." .. self.Name
end
function EnumItemMeta.IsA(self, name)
	return name == self.EnumType._name
end

local function enumType(name)
	local items = {}
	local count = 0
	local enum = { _name = name }
	local function item(key)
		local found = items[key]
		if not found then
			found = setmetatable({ Name = key, Value = count, EnumType = enum }, EnumItemMeta)
			count += 1
			items[key] = found
		end
		return found
	end
	return setmetatable(enum, {
		__type = "Enum",
		__tostring = function()
			return "Enum." .. name
		end,
		__index = function(_, key)
			if key == "GetEnumItems" then
				return function()
					local list = {}
					for _, found in items do
						table.insert(list, found)
					end
					table.sort(list, function(a, b)
						return a.Value < b.Value
					end)
					return list
				end
			elseif key == "FromName" then
				return function(_, itemName)
					return item(itemName)
				end
			elseif key == "FromValue" then
				return function(_, value)
					for _, found in items do
						if found.Value == value then
							return found
						end
					end
					return nil
				end
			end
			return item(key)
		end,
	})
end

Types.Enum = setmetatable({}, {
	__type = "Enums",
	__index = function(self, key)
		local enum = enumType(key)
		rawset(self, key, enum)
		return enum
	end,
})

-- ---------------------------------------------------------------- Random (belirlenimli; Roblox'un dizisiyle aynı değil)
local RandomMeta = { __type = "Random" }
RandomMeta.__index = RandomMeta

local function nextRaw(self)
	self._state = (self._state * 1664525 + 1013904223) % 4294967296
	return self._state
end
function RandomMeta.NextNumber(self, min, max)
	local high = math.floor(nextRaw(self) / 65536)
	local low = math.floor(nextRaw(self) / 65536)
	local unit = (high * 65536 + low) / 4294967296
	if min == nil then
		return unit
	end
	return min + (max - min) * unit
end
function RandomMeta.NextInteger(self, min, max)
	return min + math.floor(self:NextNumber() * (max - min + 1))
end
function RandomMeta.NextUnitVector(self)
	local z = self:NextNumber(-1, 1)
	local angle = self:NextNumber(0, math.pi * 2)
	local r = math.sqrt(1 - z * z)
	return vec3(r * math.cos(angle), r * math.sin(angle), z)
end
function RandomMeta.Shuffle(self, list)
	for i = #list, 2, -1 do
		local j = self:NextInteger(1, i)
		list[i], list[j] = list[j], list[i]
	end
end
function RandomMeta.Clone(self)
	return setmetatable({ _state = self._state }, RandomMeta)
end
Types.Random = {
	new = function(seed)
		local self = setmetatable({ _state = math.floor(seed or os.time()) % 4294967296 }, RandomMeta)
		nextRaw(self)
		nextRaw(self)
		return self
	end,
}

-- ---------------------------------------------------------------- küçük kayıt türleri
local function recordType(typeName, methods)
	local meta = { __type = typeName }
	meta.__index = methods or {}
	return function(fields)
		return setmetatable(fields, meta)
	end
end

local newRect = recordType("Rect")
Types.Rect = {
	new = function(a, b, c, d)
		local min, max
		if type(a) == "table" then
			min, max = a, b
		else
			min, max = vec2(a, b), vec2(c, d)
		end
		return newRect({ Min = min, Max = max, Width = max.X - min.X, Height = max.Y - min.Y })
	end,
}

local newRegion3 = recordType("Region3", {
	ExpandToGrid = function(self, resolution)
		local half = self.Size / 2
		local centre = self.CFrame.Position
		local min, max = centre - half, centre + half
		local function down(v)
			return math.floor(v / resolution) * resolution
		end
		local function up(v)
			return math.ceil(v / resolution) * resolution
		end
		return Types.Region3.new(vec3(down(min.X), down(min.Y), down(min.Z)), vec3(up(max.X), up(max.Y), up(max.Z)))
	end,
})
Types.Region3 = {
	new = function(min, max)
		local centre = (min + max) / 2
		return newRegion3({ CFrame = cframe(centre.X, centre.Y, centre.Z, 1, 0, 0, 0, 1, 0, 0, 0, 1), Size = max - min })
	end,
}

local newRay = recordType("Ray", {
	ClosestPoint = function(self, point)
		local unit = self.Direction.Unit
		local along = math.max((point - self.Origin):Dot(unit), 0)
		return self.Origin + unit * along
	end,
	Distance = function(self, point)
		return (self:ClosestPoint(point) - point).Magnitude
	end,
})
Types.Ray = {
	new = function(origin, direction)
		local ray = newRay({ Origin = origin or vec3(0, 0, 0), Direction = direction or vec3(0, 0, -1) })
		return ray
	end,
}

local newTweenInfo = recordType("TweenInfo")
Types.TweenInfo = {
	new = function(time, style, direction, repeatCount, reverses, delayTime)
		return newTweenInfo({
			Time = time or 1,
			EasingStyle = style or Types.Enum.EasingStyle.Quad,
			EasingDirection = direction or Types.Enum.EasingDirection.Out,
			RepeatCount = repeatCount or 0,
			Reverses = reverses or false,
			DelayTime = delayTime or 0,
		})
	end,
}

local newNumberRange = recordType("NumberRange")
Types.NumberRange = {
	new = function(min, max)
		return newNumberRange({ Min = min, Max = max or min })
	end,
}

local newNumberSequenceKeypoint = recordType("NumberSequenceKeypoint")
Types.NumberSequenceKeypoint = {
	new = function(time, value, envelope)
		return newNumberSequenceKeypoint({ Time = time, Value = value, Envelope = envelope or 0 })
	end,
}
local newNumberSequence = recordType("NumberSequence")
Types.NumberSequence = {
	new = function(a, b)
		local keypoints
		if type(a) == "table" then
			keypoints = a
		else
			keypoints = {
				Types.NumberSequenceKeypoint.new(0, a),
				Types.NumberSequenceKeypoint.new(1, if b == nil then a else b),
			}
		end
		return newNumberSequence({ Keypoints = keypoints })
	end,
}

local newColorSequenceKeypoint = recordType("ColorSequenceKeypoint")
Types.ColorSequenceKeypoint = {
	new = function(time, value)
		return newColorSequenceKeypoint({ Time = time, Value = value })
	end,
}
local newColorSequence = recordType("ColorSequence")
Types.ColorSequence = {
	new = function(a, b)
		local keypoints
		if Types.typeof(a) == "Color3" then
			keypoints =
				{ Types.ColorSequenceKeypoint.new(0, a), Types.ColorSequenceKeypoint.new(1, if b == nil then a else b) }
		else
			keypoints = a
		end
		return newColorSequence({ Keypoints = keypoints })
	end,
}

local function newParams(typeName)
	local make = recordType(typeName, {
		AddToFilter = function(self, instances)
			local list = if Types.typeof(instances) == "Instance" then { instances } else instances
			for _, instance in list do
				table.insert(self.FilterDescendantsInstances, instance)
			end
		end,
	})
	return {
		new = function()
			return make({
				FilterDescendantsInstances = {},
				FilterType = Types.Enum.RaycastFilterType.Exclude,
				IgnoreWater = false,
				CollisionGroup = "Default",
				RespectCanCollide = false,
				MaxParts = 0,
			})
		end,
	}
end
Types.RaycastParams = newParams("RaycastParams")
Types.OverlapParams = newParams("OverlapParams")

local newFont = recordType("Font")
local function font(family, weight, style)
	return newFont({
		Family = family or "rbxasset://fonts/families/SourceSansPro.json",
		Weight = weight or Types.Enum.FontWeight.Regular,
		Style = style or Types.Enum.FontStyle.Normal,
		Bold = false,
	})
end
Types.Font = {
	new = font,
	fromEnum = function(item)
		return font("rbxasset://fonts/families/" .. item.Name .. ".json")
	end,
	fromName = function(name, weight, style)
		return font("rbxasset://fonts/families/" .. name .. ".json", weight, style)
	end,
	fromId = function(id, weight, style)
		return font("rbxassetid://" .. tostring(id), weight, style)
	end,
}

local newBrickColor = recordType("BrickColor")
local BRICK_COLORS = {
	White = { 242, 243, 243 },
	Black = { 27, 42, 53 },
	["Bright red"] = { 196, 40, 28 },
	["Bright blue"] = { 13, 105, 172 },
	["Bright green"] = { 75, 151, 75 },
	["Bright yellow"] = { 245, 205, 48 },
	["Medium stone grey"] = { 163, 162, 165 },
	["Dark stone grey"] = { 99, 95, 98 },
	["Really black"] = { 17, 17, 17 },
	["Institutional white"] = { 248, 248, 248 },
}
local function brickColor(name)
	local rgb = BRICK_COLORS[name] or BRICK_COLORS["Medium stone grey"]
	return newBrickColor({ Name = name, Number = 194, Color = color3(rgb[1] / 255, rgb[2] / 255, rgb[3] / 255) })
end
Types.BrickColor = {
	new = function(value)
		return brickColor(if type(value) == "string" then value else "Medium stone grey")
	end,
	random = function()
		return brickColor("Medium stone grey")
	end,
	White = function()
		return brickColor("White")
	end,
	Black = function()
		return brickColor("Black")
	end,
	Red = function()
		return brickColor("Bright red")
	end,
	Blue = function()
		return brickColor("Bright blue")
	end,
	Green = function()
		return brickColor("Bright green")
	end,
	Yellow = function()
		return brickColor("Bright yellow")
	end,
	Gray = function()
		return brickColor("Medium stone grey")
	end,
}

local newPhysical = recordType("PhysicalProperties")
Types.PhysicalProperties = {
	new = function(density, friction, elasticity, frictionWeight, elasticityWeight)
		return newPhysical({
			Density = if type(density) == "number" then density else 1,
			Friction = friction or 0.3,
			Elasticity = elasticity or 0.5,
			FrictionWeight = frictionWeight or 1,
			ElasticityWeight = elasticityWeight or 1,
		})
	end,
}

local newDateTime = recordType("DateTime", {
	ToIsoDate = function(self)
		return os.date("!%Y-%m-%dT%H:%M:%SZ", self.UnixTimestamp)
	end,
	ToUniversalTime = function(self)
		return os.date("!*t", self.UnixTimestamp)
	end,
	ToLocalTime = function(self)
		return os.date("!*t", self.UnixTimestamp)
	end,
	FormatUniversalTime = function(self)
		return os.date("!%Y-%m-%d %H:%M:%S", self.UnixTimestamp)
	end,
	FormatLocalTime = function(self)
		return os.date("!%Y-%m-%d %H:%M:%S", self.UnixTimestamp)
	end,
})
local function dateTime(seconds)
	return newDateTime({ UnixTimestamp = math.floor(seconds), UnixTimestampMillis = math.floor(seconds * 1000) })
end
Types.DateTime = {
	now = function()
		return dateTime(os.time())
	end,
	fromUnixTimestamp = dateTime,
	fromUnixTimestampMillis = function(millis)
		return dateTime(millis / 1000)
	end,
}

return Types
