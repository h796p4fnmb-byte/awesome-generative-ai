#!/usr/bin/env python3
"""
Generates a runnable Luau bundle from src/shared and executes the assertions in
tools/smoketest_cases.luau against it.

Why a generator: the game's modules use Roblox instance requires
(`require(script.Parent.Lib.TableKit)`), which the standalone Luau CLI has no
notion of. This walks src/shared, wraps each module in a closure that receives
its own `script` node and a `require` shim, and stubs the handful of Roblox
globals the pure modules touch (Vector3, Color3, Enum, NumberRange, Random,
task, game:GetService). Nothing in the bundle is shipped to Roblox -- it exists
so `Config/init.luau`'s cross-reference validation and the inventory, economy
and progression maths can be run in CI without Studio.
"""

import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SHARED = os.path.join(ROOT, "src", "shared")
CASES = os.path.join(ROOT, "tools", "smoketest_cases.luau")
OUT = os.path.join(ROOT, ".tools", "smoketest_bundle.luau")

PRELUDE = r"""
-- ---------------------------------------------------------------------------
-- Roblox stubs. Only what src/shared actually touches.
-- ---------------------------------------------------------------------------

local Vector3Meta = {}
Vector3Meta.__index = Vector3Meta
function Vector3Meta.__add(a, b)
	return Vector3.new(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
end
function Vector3Meta.__sub(a, b)
	return Vector3.new(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
end
function Vector3Meta.__mul(a, b)
	if type(b) == "number" then
		return Vector3.new(a.X * b, a.Y * b, a.Z * b)
	end
	return Vector3.new(a.X * b.X, a.Y * b.Y, a.Z * b.Z)
end
function Vector3Meta.__div(a, b)
	return Vector3.new(a.X / b, a.Y / b, a.Z / b)
end
function Vector3Meta:Lerp(other, alpha)
	return Vector3.new(
		self.X + (other.X - self.X) * alpha,
		self.Y + (other.Y - self.Y) * alpha,
		self.Z + (other.Z - self.Z) * alpha
	)
end

Vector3 = {}
function Vector3.new(x, y, z)
	local v = setmetatable({ X = x or 0, Y = y or 0, Z = z or 0 }, Vector3Meta)
	v.Magnitude = math.sqrt(v.X * v.X + v.Y * v.Y + v.Z * v.Z)
	return v
end
Vector3.zero = Vector3.new(0, 0, 0)
Vector3.xAxis = Vector3.new(1, 0, 0)
Vector3.yAxis = Vector3.new(0, 1, 0)

local Vector2Meta = {}
Vector2Meta.__index = Vector2Meta
function Vector2Meta.__div(a, b)
	return Vector2.new(a.X / b, a.Y / b)
end
function Vector2Meta.__add(a, b)
	return Vector2.new(a.X + b.X, a.Y + b.Y)
end
Vector2 = {}
function Vector2.new(x, y)
	return setmetatable({ X = x or 0, Y = y or 0 }, Vector2Meta)
end

local Color3Meta = {}
Color3Meta.__index = Color3Meta
function Color3Meta:Lerp(other, alpha)
	return Color3.new(
		self.R + (other.R - self.R) * alpha,
		self.G + (other.G - self.G) * alpha,
		self.B + (other.B - self.B) * alpha
	)
end
Color3 = {}
function Color3.new(r, g, b)
	return setmetatable({ R = r or 0, G = g or 0, B = b or 0 }, Color3Meta)
end
function Color3.fromRGB(r, g, b)
	return Color3.new((r or 0) / 255, (g or 0) / 255, (b or 0) / 255)
end

NumberRange = {}
function NumberRange.new(min, max)
	return { Min = min, Max = max or min }
end

-- Enum.<Category>.<Item> resolves to a token that stringifies sensibly.
local function enumCategory(categoryName)
	return setmetatable({}, {
		__index = function(_, itemName)
			return { Name = itemName, EnumType = categoryName }
		end,
	})
end
Enum = setmetatable({}, {
	__index = function(_, categoryName)
		return enumCategory(categoryName)
	end,
})

-- A tiny deterministic PRNG. Only needs to be well-distributed enough for the
-- assertions; it is never used to produce shipped values.
local RandomMeta = {}
RandomMeta.__index = RandomMeta
function RandomMeta:_next()
	self._state = (self._state * 1103515245 + 12345) % 2147483648
	return self._state / 2147483648
end
function RandomMeta:NextNumber(min, max)
	local value = self:_next()
	if min == nil then
		return value
	end
	return min + value * ((max or 1) - min)
end
function RandomMeta:NextInteger(min, max)
	return math.floor(min + self:_next() * (max - min + 1 - 1e-9))
end
Random = {}
function Random.new(seed)
	return setmetatable({ _state = (seed or 12345) % 2147483648 }, RandomMeta)
end

task = {
	spawn = function(fn, ...)
		local thread = coroutine.create(fn)
		coroutine.resume(thread, ...)
		return thread
	end,
	defer = function(fn, ...)
		return task.spawn(fn, ...)
	end,
	delay = function()
		return nil -- timers are meaningless in a one-shot bundle
	end,
	wait = function()
		return 0
	end,
	cancel = function() end,
}

local services = {
	RunService = {
		IsStudio = function()
			return false
		end,
		IsServer = function()
			return true
		end,
		IsClient = function()
			return false
		end,
	},
}
game = {
	GetService = function(_, name)
		return services[name] or {}
	end,
	JobId = "smoketest",
}
workspace = {}

-- ---------------------------------------------------------------------------
-- Virtual instance tree + require shim
-- ---------------------------------------------------------------------------

local MODULES = {}
local NODES = {}

local function makeNode(name, parent, path)
	local children = {}
	local node
	node = setmetatable({}, {
		__index = function(_, key)
			if key == "Name" then
				return name
			elseif key == "Parent" then
				return parent
			elseif key == "__path" then
				return path
			elseif key == "__children" then
				return children
			end
			local child = children[key]
			if child then
				return child
			end
			error(`[smoketest] "{path}" has no child "{tostring(key)}"`, 2)
		end,
	})
	NODES[path] = node
	return node, children
end

local childTables = {}

local function node(path, name, parentPath)
	local parent = parentPath and NODES[parentPath] or nil
	local created, children = makeNode(name, parent, path)
	childTables[path] = children
	if parentPath then
		childTables[parentPath][name] = created
	end
	return created
end

local cache = {}
local function shimRequire(target)
	local path = target.__path
	local factory = MODULES[path]
	if not factory then
		error(`[smoketest] "{path}" is not a module`, 2)
	end
	if cache[path] == nil then
		cache[path] = factory(target, shimRequire)
	end
	return cache[path]
end
"""


def collect():
    """Returns (folders, modules) as (path, name, parent_path) tuples."""
    folders, modules = [], []

    def walk(fs_dir, path, parent_path):
        entries = sorted(os.listdir(fs_dir))
        # A folder containing init.luau becomes a module whose children are the
        # rest of the folder, exactly as Rojo maps it.
        has_init = "init.luau" in entries
        if has_init:
            modules.append((path, path.split(".")[-1], parent_path,
                            os.path.join(fs_dir, "init.luau")))
        elif parent_path is not None:
            folders.append((path, path.split(".")[-1], parent_path))

        for entry in entries:
            full = os.path.join(fs_dir, entry)
            if os.path.isdir(full):
                walk(full, f"{path}.{entry}", path)
            elif entry.endswith(".luau") and entry != "init.luau":
                name = entry[: -len(".luau")]
                modules.append((f"{path}.{name}", name, path, full))

    folders.append(("Blackout", "Blackout", None))
    walk(SHARED, "Blackout", None)
    return folders, modules


def generate():
    folders, modules = collect()

    # Net needs RemoteEvents and a live DataModel; it is not part of the pure
    # surface this test covers.
    modules = [m for m in modules if not m[0].endswith(".Net")]

    out = [PRELUDE, "\n-- tree ---------------------------------------------------------------\n"]
    out.append('node("Blackout", "Blackout", nil)\n')
    for path, name, parent in folders:
        if parent is None:
            continue
        out.append(f'node("{path}", "{name}", "{parent}")\n')
    for path, name, parent, _ in modules:
        if parent is not None:
            out.append(f'node("{path}", "{name}", "{parent}")\n')

    out.append("\n-- modules ------------------------------------------------------------\n")
    for path, _, _, fs_path in modules:
        with open(fs_path) as handle:
            source = handle.read()
        out.append(f'MODULES["{path}"] = function(script, require)\n')
        out.append(source)
        out.append("\nend\n")

    with open(CASES) as handle:
        out.append("\n-- assertions ---------------------------------------------------------\n")
        out.append("local Blackout = NODES[\"Blackout\"]\n")
        out.append("local require = shimRequire\n")
        out.append(handle.read())

    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w") as handle:
        handle.write("".join(out))
    return OUT


if __name__ == "__main__":
    bundle = generate()
    luau = os.environ.get("LUAU", os.path.join(ROOT, ".tools", "luau"))
    if not os.path.exists(luau):
        print(f"luau CLI not found at {luau}; run ./tools/check.sh first", file=sys.stderr)
        sys.exit(1)
    sys.exit(subprocess.call([luau, bundle]))
