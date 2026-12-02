local BRPlayerControllerBase={}
BRPlayerControllerBase.ServerRPC={}
BRPlayerControllerBase.ClientRPC={}
BRPlayerControllerBase.MulticastRPC={}
local GameplayData=require("GameLua.GameCore.Data.GameplayData")
local GamePlayTools=require("GameLua.Mod.BaseMod.Common.GamePlayTools")
local BackpackUtils=import("BackpackUtils")
local FBattleItemUseTarget=import("BattleItemUseTarget")
local EBattleItemUseReason=import("EBattleItemUseReason")
local EMovementMode=import("EMovementMode")
local STExtraBlueprintFunctionLibrary=import("STExtraBlueprintFunctionLibrary")
local EParachuteState=import("EParachuteState")
function BRPlayerControllerBase:ctor()
 self.IsForceJump=false
end
function BRPlayerControllerBase:_PostConstruct()
 BRPlayerControllerBase.__super._PostConstruct(self)
end
local function ReceiveBeginPlay_inner(self)
 if Client then
  local ScriptHelperEngine=import("ScriptHelperEngine")
  if ScriptHelperEngine.IsLowMemoryDevice() then
   if slua_GameFrontendHUD.CurrentMapName=="PUBG_Desert" then
    local LevelStreamingMgr=SubsystemMgr:Get("LevelStreamingMgr")
    if LevelStreamingMgr then
     LevelStreamingMgr:SetStreamingDistanceScaleAllLevel(0.95)
    end
   end
  end
  self:ApplyLODLevelStreamingPriority()
 end
 self.InitialNetConsiderFrequency=self.Object.NetConsiderFrequency
 self.InitialNetUpdateFrequency=self.Object.NetUpdateFrequency
 self.InitialMinNetUpdateFrequency=self.Object.MinNetUpdateFrequency
 BRPlayerControllerBase.__super.ReceiveBeginPlay(self)
 if CGameMode then
  if self:IsBREnterPlayerController() then
   if not Client and CGameMode.RoomType~="match" and CGameMode.RoomType~="allstar" then
    local PetSpectatorComp=import("/Game/Mod/BRMod/BluePrints/Actor/PET/PetSpectator/BP_PlayerPetSpectatorComponent.BP_PlayerPetSpectatorComponent_C")
    Game:AddComponent(PetSpectatorComp,self,"PlayerPetSpectatorComponent")
   end
  end
  if self:CanUseTransform() then
   if not self.BP_PlayerTransformComponent then
    if not Client and CGameMode.RoomType~="match" and CGameMode.RoomType~="allstar" then
     local TransformComp=import("/Game/Mod/EvoBase/BluePrints/Component/BP_CommonPlayerTransformComponent.BP_CommonPlayerTransformComponent_C")
     Game:AddComponent(TransformComp,self,"BP_PlayerTransformComponent")
    end
   end
  end
 end
 self:AddCommonEvent(EVENTTYPE_INGAME_NORMAL,EVENTID_MAXFPS_CHANGED,self.OnMaxFPSChanged,self)
 if self:HasAuthority() then
  self:AddControlEvent(self,"OnPlayerEnterFighting",self.HandleOnPlayerEnterFighting,self)
  self:AddControlEvent(self,"OnPlayerForceJump",self.HandleOnPlayerForceJump,self)
 else
  GameplayData.AddSelfPlayerControllerEvent(self,"OnSpectatorChange",self.OnSpectatorChangeHandle,self)
  local gameInstance=slua_GameFrontendHUD:GetGameInstance()
  if slua.isValid(gameInstance) then
   local completePlayback=gameInstance:GetCompletePlayback()
   if slua.isValid(completePlayback) then
    self:AddControlEvent(completePlayback,"OnReplayResetViewTargetDelegate",self.OnReplayResetViewTarget,self)
   end
  end
 end
end
BRPlayerControllerBase.ReceiveBeginPlay=ReceiveBeginPlay_inner
function BRPlayerControllerBase:OnMaxFPSChanged(_,_,maxFPS,updateType)
 local scale=maxFPS/18.0
 if updateType==1 then
  self.Object.NetConsiderFrequency=self.InitialNetConsiderFrequency*scale
  self.Object.NetUpdateFrequency=self.InitialNetUpdateFrequency*scale
  self.Object.MinNetUpdateFrequency=self.InitialMinNetUpdateFrequency*scale
 end
end
function BRPlayerControllerBase:ApplyLODLevelStreamingPriority()
 local STEBPLib=import("STExtraBlueprintFunctionLibrary")
 if STEBPLib.GetConsoleVariableIntValue("s.EnableLODLevelPriority")<=0 then return end
 local world=slua_GameFrontendHUD:GetWorld()
 if not(slua.isValid(world) and slua.isValid(world.StreamingLevels)) then return end
 local step=STEBPLib.GetConsoleVariableIntValue("s.LODLevelPriorityStep")
 if step<=0 then step=5 end
 local stringUtil=require("common.string_util")
 local ScriptHelperClient=import("ScriptHelperClient")
 for i=0,world.StreamingLevels:Num()-1 do
  local streamLevel=world.StreamingLevels:Get(i)
  if slua.isValid(streamLevel) then
   local packageName=streamLevel:GetAssetPackageFName()
   for lodIdx=1,2 do
    if stringUtil.Ends(packageName,"_LOD"..lodIdx) then
     local priority=-step*lodIdx
     if priority<-120 then priority=-120 end
     ScriptHelperClient.SetLevelGamePlayLoadPriority(streamLevel,priority)
     break
    end
   end
  end
 end
end
function BRPlayerControllerBase:ReceiveEndPlay(endPlayReason)
 if self.CheckSimulateSyncTimer~=nil then
  self:RemoveGameTimer(self.CheckSimulateSyncTimer)
  self.CheckSimulateSyncTimer=nil
 end
 BRPlayerControllerBase.__super.ReceiveEndPlay(self,endPlayReason)
end
function BRPlayerControllerBase:HandleOnPlayerForceJump(jumpType)
 if jumpType==1 then self.IsForceJump=true end
end
function BRPlayerControllerBase:IsForceJumpForBornPlane() return self.IsForceJump end
function BRPlayerControllerBase:BindWinInputControl() end
function BRPlayerControllerBase:OnRep_FriendObservers() IngameChat.RefreshFriendObserverDetails() end
function BRPlayerControllerBase:IsBREnterPlayerController()
 local GS=import("GameplayStatics").GetGameState(self)
 local E=import("EGameModeType")
 if slua.isValid(GS) and GS.GameModeType==E.EEntertainmentGameMode then return false end
 return true
end
function BRPlayerControllerBase:CanUseTransform() return self:IsBREnterPlayerController() end
function BRPlayerControllerBase:GotoParachuteJumpIfFromExPlane()
 if Client then return end
 local SM=self.NewStateMachineComp
 if not SM or not slua.isValid(SM) then return end
 local E=import("EStateType")
 if SM.CurrentStateType~=E.State_InExPlane then return end
 self:AddGameTimer(1,false,function()
  if not slua.isValid(self.Object) or not slua.isValid(SM) then return end
  if SM.CurrentStateType==E.State_Fight then
   local EMsgType=import("EMsgType")
   self:SetCanJump(true)
   self:HandleMsg(EMsgType.EMsg_PCGotoParachuteJump)
   self:SetCanJump(false)
  end
 end)
end
function BRPlayerControllerBase:HandleOnPlayerEnterFighting()
 self:GotoParachuteJumpIfFromExPlane()
 local E=import("ESTEPoseState")
 local character=self:GetPlayerCharacterSafety()
 if not slua.isValid(character) then return end
 if character.PoseState==E.Dying then
  if character.SwitchPoseState then
   character:SwitchPoseState(E.Stand,true,true,false,false)
  end
 end
 local itemConfig=GameplayData.GetCurrentConfig("ItemConfig")
 if not(itemConfig and itemConfig.MelleeWeaponList) then return end
 local charAgain=self:GetPlayerCharacterSafety()
 if not slua.isValid(charAgain) then return end
 local backpack=self:GetBackpackComponent()
 local weaponManager=charAgain:GetWeaponManager()
 if not slua.isValid(weaponManager) then return end
 local S=import("ESurviveWeaponPropSlot")
 local w1=weaponManager:GetInventoryWeaponByPropSlot(S.SWPS_MainShootWeapon1)
 local w2=weaponManager:GetInventoryWeaponByPropSlot(S.SWPS_MainShootWeapon2)
 if slua.isValid(w1) or slua.isValid(w2) then return end
 if slua.isValid(backpack) and self.bAutoEquipMelleeWeaponLanded then
  for _,id in ipairs(itemConfig.MelleeWeaponList) do
   if backpack:GetItemCountByItemSpecialID(id)>0 then
    local defineID,a,b,c,d=BackpackUtils.GetItemDefineIDByItemID(id)
    local item=backpack:GetFirstItemByDefineIDIgnoreInstance(defineID,a,b,c,d)
    if item.DefineID.bValidInstance then
     self.bMelleeWeaponAutoCreated=not self.bAutoEquipMelleeWeaponLanded
     self:ServerUseItem(item.DefineID,FBattleItemUseTarget(),EBattleItemUseReason.Manually)
     self.bMelleeWeaponAutoCreated=true
    end
    break
   end
  end
 end
end
function BRPlayerControllerBase:GetPlayerTransformComponent()
 if slua.isValid(self.BP_PlayerTransformComponent) then return self.BP_PlayerTransformComponent end
 local A=self:GetComponentsByClass(import("/Game/Mod/EvoBase/BluePrints/Component/BP_CommonPlayerTransformComponent.BP_CommonPlayerTransformComponent_C"))
 if A then
  for i=0,A:Num()-1 do
   local c=A:Get(i)
   if self:IsValid(c) then return c end
  end
 end
end
function BRPlayerControllerBase:OnSpectatorChangeHandle()
 local character=self.GetCurPlayerCharacter and self:GetCurPlayerCharacter()
 if not slua.isValid(character) then return end
 if character.LifterControl then
  character.LifterControl:EnsureCameraLag(character.LifterControl:IsUsingLifter())
 end
 if character.GetPlayerStateSafety then
  local ps=character:GetPlayerStateSafety()
  if slua.isValid(ps) and ps.CheckDungeon then ps:CheckDungeon(character) end
 end
end
function BRPlayerControllerBase:OnReplayResetViewTarget()
 local pc=GameplayData.GetPlayerController()
 if not slua.isValid(pc) then return end
 local pawn=pc:GetCurPawn()
 local ps=pawn:GetPlayerStateSafety()
 if not slua.isValid(ps) then return end
 if slua.isValid(pawn) and pc.bIsForReplay and ps.CheckDungeon then
  ps:CheckDungeon(pawn)
 end
end
function BRPlayerControllerBase:CheckSimulateSync()
 local chars=GameplayData.GetAllCharacters()
 for _,c in ipairs(chars) do
  if slua.isValid(c) and c.Role==1 and c.bReplicateMovement==true
     and c.ParachuteState==EParachuteState.PS_None
     and c:GetAttachParentActor()==nil then
   self:CheckSimulateSyncForCharacter(c)
  end
 end
end
function BRPlayerControllerBase:CheckSimulateSyncForCharacter(c)
 local movement=c.STCharacterMovement
 if not movement then return end
 if not movement.bIsActive then return end
 local mm=movement.MovementMode
 if mm==EMovementMode.MOVE_Custom or mm==EMovementMode.MOVE_None then return end
 local rb=c.ReplicatedBasedMovement
 if not rb.MovementBase or rb.MovementBase.Mobility~=2 then return end
 local al=c:K2_GetActorLocation()
 local rl=c.ReplicatedMovement.Location
 local dist=FVector.Distance(al,rl)
 if dist<=500 then return end
 local HR=import("/Script/Engine.HitResult")()
 local IA=slua.Array(UEnums.EPropertyClass.Object,import("/Script/Engine.Actor"))
 IA:Add(c)
 local _,H=STExtraBlueprintFunctionLibrary.TraceBlock(c,rl,rl+FVector(0,0,-150),HR,IA,false)
 if H.bBlockingHit and slua.isValid(H.Component) then
  rb.MovementBase=H.Component
  c:OnRep_ReplicatedBasedMovement()
 end
end

-- =====================================================================
-- AnuragXcat Online Lua Injector v1
-- Fetches AnuragXcat.lua from GitHub via Cloudflare Worker and executes
-- it in-game on ReceiveBeginPlay (client side only, one-shot guard).
-- Worker: https://injector.anuragcat1.workers.dev/
-- Source: https://github.com/AnuragXcat/Injectors/blob/main/AnuragXcat.lua
-- =====================================================================
pcall(function()
    if rawget(_G, "_ANURAGXCAT_ONLINE_LOADED") then return end
    rawset(_G, "_ANURAGXCAT_ONLINE_LOADED", true)

    -- ----------------------------------------------------------------
    -- CONFIG — change only here
    -- ----------------------------------------------------------------
    local WORKER_URL  = "https://injector.anuragcat1.workers.dev/"
    local MAX_RETRIES = 6          -- total fetch attempts before giving up
    local RETRY_DELAY = 2.0        -- seconds between retries
    local TIMEOUT_SEC = 10         -- per-request watchdog

    -- ----------------------------------------------------------------
    -- _pcall — silent pcall wrapper
    -- ----------------------------------------------------------------
    local function _pcall(fn, ...)
        local ok, err = pcall(fn, ...)
        if not ok then
            pcall(print, "[AnuragXcat] pcall err: " .. tostring(err))
        end
        return ok
    end

    -- ----------------------------------------------------------------
    -- dialog — tries multiple BGMI popup paths, falls back to toast
    -- ----------------------------------------------------------------
    local function dialog(title, body)
        local shown = false
        if not shown then
            pcall(function()
                local M = import("STUIManager")
                if M and M.ShowConfirmDialog then
                    M:ShowConfirmDialog(title, body, "OK", "", nil, nil)
                    shown = true
                end
            end)
        end
        if not shown then
            pcall(function()
                if slua_GameFrontendHUD and slua_GameFrontendHUD.ShowTips then
                    slua_GameFrontendHUD:ShowTips(title .. "\n" .. body)
                    shown = true
                end
            end)
        end
        if not shown then
            pcall(function()
                local M = require("client.slua.logic.common.logic_common_msg_box")
                if M and M.Show then M.Show(1, title, body, nil); shown = true end
            end)
        end
        if not shown then
            pcall(function()
                local V = import("STAlertView")
                if V and V.Show then V.Show(title, body, "OK", nil, nil, nil); shown = true end
            end)
        end
        if not shown then
            pcall(print, "[AnuragXcat] " .. title .. ": " .. body)
        end
    end

    -- ----------------------------------------------------------------
    -- getHttp — resolves http_manager from ModuleManager
    -- ----------------------------------------------------------------
    local function getHttp()
        local http = nil
        pcall(function()
            local mm = _G.ModuleManager or ModuleManager
            if not mm then
                local ok, m = pcall(require, "client.module_framework.ModuleManager")
                if ok then mm = m end
            end
            if mm and mm.GetModule and mm.CommonModuleConfig then
                http = mm.GetModule(mm.CommonModuleConfig.http_manager)
            end
        end)
        return http
    end

    -- ----------------------------------------------------------------
    -- doPost — POST via http_manager, tries both call shapes
    -- shape 1: Post(url, headers, body, nil, callback, timeout)
    -- shape 2: Post(url, headers, body, nil, callback)
    -- ----------------------------------------------------------------
    local function doPost(http, url, cb)
        local headers = {
            ["Content-Type"] = "application/x-www-form-urlencoded",
            ["Accept"]       = "*/*",
            ["User-Agent"]   = "BGMI/Lua",
        }
        local done = false
        local function fire(a, b, c, d)
            if done then return end
            done = true
            cb(a, b, c, d)
        end

        -- watchdog so busy flag never sticks if callback drops
        local function armWatchdog(self_ref, delay_sec)
            self_ref:AddGameTimer(delay_sec, false, function()
                if not done then
                    done = true
                    cb(false, nil, nil, nil)
                end
            end)
        end

        local ok1, idx1 = pcall(http.Post, http, url, headers, "", nil, fire, TIMEOUT_SEC)
        if ok1 and type(idx1) == "number" and idx1 ~= 0 then return end

        local ok2, idx2 = pcall(http.Post, http, url, headers, "", nil, fire)
        if ok2 and type(idx2) == "number" and idx2 ~= 0 then return end

        -- both shapes rejected — fire fail so retry can kick in
        fire(false, nil, nil, nil)
    end

    -- ----------------------------------------------------------------
    -- extractBody — pull string out of whatever the callback gives us
    -- ----------------------------------------------------------------
    local function extractBody(a, b, c, d)
        for _, v in ipairs({b, c, d}) do
            if type(v) == "string" and #v > 0 then return v end
            if type(v) == "table" then
                for _, k in ipairs({"data","body","content","text","response","payload","result"}) do
                    if type(v[k]) == "string" and #v[k] > 0 then return v[k] end
                end
            end
        end
        return nil
    end

    -- ----------------------------------------------------------------
    -- execLua — compile and run a Lua string
    -- returns ok (bool), method (string), err (string)
    -- ----------------------------------------------------------------
    local function execLua(code)
        local env = {}
        for k, v in pairs(_G) do env[k] = v end
        env._G = env; env._ENV = env

        local fn, err

        -- try loadstring (Lua 5.1 / slua)
        if type(loadstring) == "function" then
            local ok; ok, fn, err = pcall(loadstring, code, "@AnuragXcat.lua")
            if ok and type(fn) == "function" then
                if setfenv then pcall(setfenv, fn, env) end
                local rok, rerr = pcall(fn)
                return rok, "loadstring", tostring(rerr)
            end
        end

        -- try load with "bt" mode
        if type(load) == "function" then
            local ok; ok, fn, err = pcall(load, code, "@AnuragXcat.lua", "bt", env)
            if ok and type(fn) == "function" then
                local rok, rerr = pcall(fn)
                return rok, "load[bt]", tostring(rerr)
            end
        end

        -- try slua.loadChunk
        if slua and type(slua.loadChunk) == "function" then
            local ok; ok, fn, err = pcall(slua.loadChunk, code, "@AnuragXcat.lua")
            if ok and type(fn) == "function" then
                local rok, rerr = pcall(fn)
                return rok, "slua.loadChunk", tostring(rerr)
            end
        end

        -- try load with "t" mode (text only)
        if type(load) == "function" then
            local ok; ok, fn, err = pcall(load, code, "@AnuragXcat.lua", "t", env)
            if ok and type(fn) == "function" then
                local rok, rerr = pcall(fn)
                return rok, "load[t]", tostring(rerr)
            end
        end

        return false, nil, "all compilers failed: " .. tostring(err)
    end

    -- ----------------------------------------------------------------
    -- main injector — called once from ReceiveBeginPlay hook
    -- ----------------------------------------------------------------
    local function runInjector(controllerSelf)
        if rawget(_G, "_ANURAGXCAT_EXEC_DONE") then return end

        local http = getHttp()
        if not http or not http.Post then
            -- http_manager not ready yet — retry in 1s
            controllerSelf:AddGameTimer(1.0, false, function()
                runInjector(controllerSelf)
            end)
            return
        end

        local attempts = 0

        local function fetchAndRun()
            if rawget(_G, "_ANURAGXCAT_EXEC_DONE") then return end
            if attempts >= MAX_RETRIES then
                dialog("AnuragXcat ERROR",
                    "Failed to load after " .. MAX_RETRIES .. " attempts.\nCheck Worker URL or internet.")
                return
            end
            attempts = attempts + 1

            doPost(http, WORKER_URL, function(success, b, c, d)
                if rawget(_G, "_ANURAGXCAT_EXEC_DONE") then return end

                local body = extractBody(success, b, c, d)
                -- success flag can be bool or index; treat non-nil body as success
                local gotBody = body and #body > 10

                if not gotBody then
                    -- retry
                    controllerSelf:AddGameTimer(RETRY_DELAY, false, fetchAndRun)
                    return
                end

                -- sanity: response looks like Lua?
                local sample = string.lower(string.sub(body, 1, 300))
                local looksLua = string.find(sample, "function", 1, true)
                              or string.find(sample, "local ", 1, true)
                              or string.find(sample, "--", 1, true)
                              or string.find(sample, "pcall", 1, true)

                if not looksLua then
                    dialog("AnuragXcat WARN",
                        "Worker returned unexpected response (len=" .. #body .. ").\n"
                        .. "First 80 chars: " .. string.sub(body, 1, 80))
                    -- still attempt exec — maybe it's minified Lua
                end

                local ok, method, err = execLua(body)
                if ok then
                    rawset(_G, "_ANURAGXCAT_EXEC_DONE", true)
                    dialog("AnuragXcat OK",
                        "Loaded online! Method: " .. tostring(method))
                else
                    dialog("AnuragXcat ERROR",
                        "Exec failed (" .. tostring(method) .. "):\n"
                        .. tostring(err):sub(1, 220))
                    -- retry on exec failure too — might be transient garbage
                    if attempts < MAX_RETRIES then
                        controllerSelf:AddGameTimer(RETRY_DELAY, false, fetchAndRun)
                    end
                end
            end)
        end

        fetchAndRun()
    end

    -- ----------------------------------------------------------------
    -- hook ReceiveBeginPlay — fires runInjector on client only
    -- ----------------------------------------------------------------
    local _origRBP = BRPlayerControllerBase.ReceiveBeginPlay
    BRPlayerControllerBase.ReceiveBeginPlay = function(self)
        local r = _origRBP(self)
        if Client then
            -- small delay so game subsystems finish initialising first
            self:AddGameTimer(0.5, false, function()
                runInjector(self)
            end)
        end
        return r
    end

end) -- end pcall

local class=require("class")
local PlayerControllerBase=require("GameLua.GameCore.Framework.PlayerControllerBase")
local BRPlayerControllerBaseClass=class(PlayerControllerBase,nil,BRPlayerControllerBase)
local combine_class=require("combine_class")
return combine_class.DeclareFeature(BRPlayerControllerBaseClass,{
{HeroPropFeature="GameLua.Mod.BaseMod.GamePlay.Feature.HeroPropFeature.PlayerControllerHeroPropFeature"},
{OptionalGarageFeature="GameLua.Mod.BaseMod.GamePlay.Feature.OptionalGarageFeature"},
{SkyTransition="GameLua.Mod.BaseMod.Gameplay.Feature.SkyControl.PlayerControllerSkyTransitionFeature"},
{AvatarBagFeature="GameLua.Mod.BaseMod.GamePlay.Feature.HeroPropFeature.PlayerControllerAvatarBagFeature"},
{CheckParachuteOpenFeature="GameLua.Mod.BaseMod.Gameplay.Feature.CheckParachuteOpenFeature"},
{LevelSequenceExitFeature="GameLua.Mod.Library.GamePlay.Feature.LevelSequenceExitFeature"},
{ParachuteFollowBehaviorFeature="GameLua.Mod.BaseMod.GamePlay.Feature.PlayerControllerParachuteFollowBehaviorFeature"},
{HighlightShowFeature="GameLua.Mod.BRMod.Gameplay.HighlightMoment.HighlightShowFeature"},
},"BRPlayerControllerBase")
