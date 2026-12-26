if SERVER then
    AddCSLuaFile()
    AddCSLuaFile("first_person_body/shared/fpb_stamina_config.lua")
    AddCSLuaFile("first_person_body/shared/fpb_stamina.lua")
end

include("first_person_body/shared/fpb_stamina_config.lua")
include("first_person_body/shared/fpb_stamina.lua")

if SERVER then
    include("first_person_body/server/fpb_stamina.lua")
end
