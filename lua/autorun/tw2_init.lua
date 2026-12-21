TW2 = TW2 or {}

if SERVER then
	AddCSLuaFile("tw2/sh_config.lua")
	AddCSLuaFile("tw2/cl_debug.lua")
end
include("tw2/sh_config.lua")
if SERVER then
	include("tw2/sv_core.lua")
	include("tw2/sv_others.lua")
	include("tw2/sv_judge.lua")
	include("tw2/sv_act.lua")
	include("tw2/sv_legs.lua")
	include("tw2/sv_factions.lua")
	print("[TW2] Total Warfare 2 loaded (server)")
else
	include("tw2/cl_debug.lua")
end
