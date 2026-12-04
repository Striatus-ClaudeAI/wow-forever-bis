-- WoW's bit library for plain Lua 5.1 (32-bit unsigned)
local function tobits(n) n = n % 4294967296; return n end
local function op(a, b, f) a, b = tobits(a), tobits(b); local r, p = 0, 1
  for _ = 1, 32 do local x, y = a % 2, b % 2; if f(x, y) then r = r + p end; a, b, p = (a - x) / 2, (b - y) / 2, p * 2 end; return r end
bit = {
  band = function(a, b, ...) local r = op(a, b, function(x, y) return x == 1 and y == 1 end); if ... then return bit.band(r, ...) end return r end,
  bor = function(a, b, ...) local r = op(a, b, function(x, y) return x == 1 or y == 1 end); if ... then return bit.bor(r, ...) end return r end,
  bxor = function(a, b) return op(a, b, function(x, y) return x ~= y end) end,
  bnot = function(a) return 4294967295 - tobits(a) end,
  lshift = function(a, n) return tobits(tobits(a) * 2 ^ n) end,
  rshift = function(a, n) return math.floor(tobits(a) / 2 ^ n) end,
}
