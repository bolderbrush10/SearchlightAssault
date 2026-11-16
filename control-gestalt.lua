local d  = require "sl-defines"
local r  = require "sl-relation"
local u  = require "sl-util"
local cs = require "control-searchlight"
local ct = require "control-turtle"
local cu = require "control-tunion"
local cgui = require "control-gui"


-- Not quite as fast as declaring locally in a function,
-- but our loops should usually be fairly small...
local pairs = pairs
local next  = next

-- Assume it'll take n ticks at worst for searchlight to spin to direction 0, orientation 0.25
-- (the facing used when targeting something occupying the exact same-position, such as the spotter)
-- Setting this too high can break entering safe mode (above d.spinFactor * 0.25, for instance)
local turnDelay = 10

local export = {}


-------------------------
-- Searchlight Gestalt --
-------------------------
--[[
{
  gID           = int (gestalt ID),
  light         = Searchlight / Alarmlight,
  signal        = SignalInterface,
  spotter       = Spotter,
  lastSpotted   = nil / tick,
  turtle        = Turtle,
  tState        = WANDER / FOLLOW  / MOVE
  tCoord        = WANDER / &entity / {x, y} (Raw signal coords)
  tOldState     = WANDER / MOVE
  tOldCoord     = WANDER / {x, y} (Raw signal coords)
  tWanderParams = .radius (deg), .rotation (deg), .min, .max (raw values)
  tAdjParams    = .angleStart(rad), .len(rad), .min, .max (bounds-checked)
  
  light.get_priority_target = has turtle == keepalive
}
]]--


export.InitTables_Gestalt = function()
  storage.gID = 0

  -- Map: gID -> Gestalt
  storage.gestalts = {}

  -- Map: gID -> Gestalt
  storage.check_power = {}

  -- Map: unit_number -> Gestalt
  -- Currently tracking: baselight/alarmlight, spotter, turtle -> Gestalt
  storage.unum_to_g = {}

  -- Map: game tick -> {gID}
  storage.spotter_timeouts = {}

  -- Map: game tick -> {gID}
  storage.animation_sync = {}
end


------------------------
-- Spawner Functions  --
------------------------


local function SpawnAlarmLight(gestalt)
  if gestalt.light.name == d.searchlightAlarmName then
    return -- Alarm already raised
  end

  local base = gestalt.light
  local raised = base.surface.create_entity{name = d.searchlightAlarmName,
                                            quality = base.quality,
                                            position = base.position,
                                            force = base.force,
                                            fast_replace = false,
                                            create_build_effect_smoke = false}

  u.CopyTurret(base, raised)
  storage.unum_to_g[base.unit_number] = nil
  storage.unum_to_g[raised.unit_number] = gestalt
  script.register_on_object_destroyed(raised)

  gestalt.light = raised
  -- Note how many times we've spotted a foe, just for fun
  raised.kills = raised.kills + 1 

  base.destroy()
end


local function SpawnBaseLight(gestalt)
  if gestalt.light.name == d.searchlightBaseName then
    return -- Alarm already cleared
  end

  local base = gestalt.light
  local cleared = base.surface.create_entity{name = d.searchlightBaseName,
                                             quality = base.quality,
                                             position = base.position,
                                             force = base.force,
                                             fast_replace = false,
                                             create_build_effect_smoke = false}

  u.CopyTurret(base, cleared)
  storage.unum_to_g[base.unit_number] = nil
  storage.unum_to_g[cleared.unit_number] = gestalt
  script.register_on_object_destroyed(cleared)

  gestalt.light = cleared

  base.destroy()
end


local function SpawnSafeLight(gestalt)
  if gestalt.light.name == d.searchlightSafeName then
    return -- Already in safe mode
  end

  local base = gestalt.light
  local safe = base.surface.create_entity{name = d.searchlightSafeName,
                                          quality = base.quality,
                                          position = base.position,
                                          force = base.force,
                                          fast_replace = false,
                                          create_build_effect_smoke = false}

  u.CopyTurret(base, safe)
  storage.unum_to_g[base.unit_number] = nil
  storage.unum_to_g[safe.unit_number] = gestalt
  script.register_on_object_destroyed(safe)
  
  gestalt.light = safe

  base.destroy()
end


export.SpawnSpotter = function(sl, turtleForce)
  local spotter = sl.surface.create_entity{name = d.spotterName,
                                           position = sl.position,
                                           force = turtleForce,
                                           create_build_effect_smoke = false}
  spotter.destructible = false

  return spotter
end


------------------------
--  Helper Functions  --
------------------------


local function newGID()
  storage.gID = storage.gID + 1
  return storage.gID
end


local function makeGestalt(sl, sigInterface, turtle, spotter)
  local g = {gID = newGID(),
             light = sl,
             signal = sigInterface,
             turtle = turtle,
             spotter = spotter,}

  storage.gestalts[g.gID] = g
  storage.unum_to_g[sl.unit_number] = g
  storage.unum_to_g[turtle.unit_number] = g
  storage.unum_to_g[sigInterface.unit_number] = g
  storage.unum_to_g[spotter.unit_number] = g

  storage.check_power[g.gID] = g

  ct.SetDefaultWanderParams(g)

  return g
end


local function BoostFriends(gestalt, spottedFoe)
  local gtRelations = storage.GestaltTunionRelations

  local repair = {}

  for tID, _ in pairs(r.getRelationLHS(gtRelations, gestalt.gID)) do
    local tu = storage.tunions[tID]

    if tu and storage.blockList[tu.turret.name] ~= nil then
      return -- Don't try boosting / disabling_by_script turrets which are in the blocklist
    end

    if not tu then
      -- Don't ask me how this happens, never happened before the SpaceAge 2.0 api
      table.insert(repair, tID)
    elseif not tu.turret or not tu.turret.valid then
      -- Again, don't ask me how this happens, never happened before the SpaceAge 2.0 api
      cu.TurretRemoved(nil, tu)
    elseif not tu.boosted and tu.turret.shooting_target == nil then
       -- Make sure turret doesn't acquire a new target while we wait to boost it next tick
       -- Arc-turrets like the flamethrower will assign themselves a target they can't reach, like worms...
       -- This means they never clear their shooting target on their own, so we'll try to clear it here and 
       -- in CheckAmmoElectricNeeds
      tu.turret.disabled_by_script = true
      tu.turret.shooting_target = nil
      cu.Boost(tu, spottedFoe)
    end
  end

  for _, tID in pairs(repair) do
    r.removeRelationRHS(storage.GestaltTunionRelations, tID)
  end
  if #repair > 0 then
    local sl = gestalt.light
    local friends = sl.surface.find_entities_filtered{area=u.GetBoostableAreaFromPosition(sl.position),
                                                      type={"fluid-turret", "electric-turret", "ammo-turret"},
                                                      force=sl.force}
    for _, f in pairs(friends) do
      cu.TurretAdded(f)
    end
  end

end


local function ResumeTargetingTurtle(g, turtlePositionToResume)
  ct.ResumeTurtleDuty(g, turtlePositionToResume)
  g.light.shooting_target = g.turtle
end


local function EnterAlarmMode(g, spottedFoe)
  SpawnAlarmLight(g)

  -- No need to keep firing the spotter while we're targeting a foe
  -- (in fact, we don't want it to fire and kick us back to warn mode)
  g.spotter.disabled_by_script = true

  r.setRelation(storage.FoeGestaltRelations, spottedFoe.unit_number, g.gID, spottedFoe)

  g.light.shooting_target = spottedFoe
  g.turtle.teleport(spottedFoe.position)
  ct.TurtleChase(g, spottedFoe)
  cs.ProcessAlarmRaiseSignals(g)

  BoostFriends(g, spottedFoe)

  cgui.updateOnEntity(g)
end


local function EnterWarnMode(g, escapedFoe)
  if g.light.name == d.searchlightBaseName then
    return -- Alarm already cleared
  end

  -- If we were spinning around in safe mode,
  -- match up our orientation to that spin so
  -- it looks smoother when we retarget the turtle
  local val = nil
  if g.light.shooting_target and g.light.shooting_target == g.spotter then
    val = ((game.tick % d.spinFactor) / d.spinFactor)
  end

  SpawnBaseLight(g)

  if val then
    g.light.orientation = val
  end

  g.spotter.disabled_by_script = false

  -- If the spotter doesn't fire again by this time,
  -- we'll go back to safe mode
  export.OpenWatch(g.gID)

  storage.check_power[g.gID] = g

  if escapedFoe then
    ResumeTargetingTurtle(g, escapedFoe.position)
  else
    ResumeTargetingTurtle(g, nil)
  end

  cs.ProcessAlarmClearSignals(g, game.tick)

  cgui.updateOnEntity(g)
end


local function EnterSafeMode(g)
  if g.light.name == d.searchlightSafeName then
    return -- Already in safe mode
  end

  SpawnSafeLight(g)

  g.turtle.disabled_by_script = true
  g.light.shooting_target = g.spotter

  cs.ProcessSafeSignals(g)

  storage.check_power[g.gID] = nil

  cgui.updateOnEntity(g)
end


local function EnterSafeModeSync(g)
  g.turtle.disabled_by_script = true
  local light = g.light
  light.shooting_target = g.spotter

  local tickTurnDelay = game.tick + turnDelay
  if not storage.animation_sync[tickTurnDelay] then
    storage.animation_sync[tickTurnDelay] = {}
  end

  table.insert(storage.animation_sync[tickTurnDelay], g.gID)
end


----------------------
--  On Tick Events  --
----------------------


-- Wouldn't need this function if there was an event for when entities run out of power
export.CheckElectricNeeds = function()
  -- Not happy about having to add this loop,
  -- but too many other mods have been blowing up our turtles somehow,
  -- so we have to do this.
  for _, g in pairs(storage.gestalts) do
    if not g.turtle.valid then

      -- Something nuked our mod's turtle, gotta try to respawn it now
      if not ct.RespawnBrokenTurtle(g) then
        -- Somehow the respawn failed, so just blow up the whole searchlight

        g.light.die() -- The on_death() event won't happen until long after this function,
                      -- so clean it up now so we don't iterate over a dead light below

        -- (It should be safe in lua to remove from a table while iterating)
        export.SearchlightRemoved(nil, false, g)
      end
    end
  end

  for _, g in pairs(storage.check_power) do
    if g.light.valid and g.signal.valid then
      g.turtle.disabled_by_script = g.light.energy <= 0
    else
      -- Something nuked our mod's searchlight, gotta remove it now
      -- (It should be safe in lua to remove from a table while iterating)
      export.SearchlightRemoved(nil, false, g)
    end
  end
end


-- Every tick, check that all spotlights are shooting at sanctioned foes,
-- and check if any unboosted turrets have been freed up & try boosting them.
-- (Heavy logic only runs while a foe is spotted, so not too performance-impacting)
-- (Boosted turrets will seek new gestalt-targets on their own before unboosting)
export.CheckGestaltFoes = function()
  if r.empty(storage.FoeGestaltRelations) then
    return
  end

  local fgRelations = storage.FoeGestaltRelations
  for fun, gIDs in pairs(r.getRelationMatrix(fgRelations)) do
    for gID, foe in pairs(gIDs) do
      local g = storage.gestalts[gID]

      if     not foe.valid
          or g.light.shooting_target == nil
          or g.light.shooting_target.unit_number ~= fun then

        if foe.valid then
          -- Retarget turtle, teleport turtle to roughly the foe's location
          EnterWarnMode(g, foe)
        else
          EnterWarnMode(g, g.turtle)
        end

        -- In lua, it's usually safe to remove from a table while iterating
        -- (If you're nil'ing entries while using pairs())
        -- (But not safe to add into a table)
        r.removeRelation(fgRelations, fun, gID)
        cu.FoeGestaltRelationRemoved(g)

      else
        BoostFriends(g, foe)
      end
    end
  end

end


------------------------
--  Aperiodic Events  --
------------------------


export.FoeDied = function(foe)
  local fgRelations = storage.FoeGestaltRelations
  local gestalts = storage.gestalts
  local gIDs = r.popRelationLHS(fgRelations, foe.unit_number)

  for gID, _ in pairs(gIDs) do
    EnterWarnMode(gestalts[gID], foe)
    cu.FoeGestaltRelationRemoved(gestalts[gID])
  end

end


export.SearchlightAdded = function(sl)
  -- Don't allow building searchlights while uninstallation desired
  if settings.global[d.uninstallMod].value then
    local p = sl.last_user
    if p then
      p.create_local_flying_text{text={"sla.sla-flytext-uninstall"}, create_at_cursor=true}
      p.play_sound({path="utility/cannot_build"})
    end
    sl.destroy()
    return
  end

  local turtle = ct.SpawnTurtle(sl, sl.surface, nil)
  local g = makeGestalt(sl,
                        cs.SpawnSignalInterface(sl),
                        turtle,
                        export.SpawnSpotter(sl, turtle.force))

  -- Register our searchlight so if it gets removed by the map editor or another mod,
  -- and thus no on_mined / on_died event is called, we can still destroy our gestalt
  script.register_on_object_destroyed(sl)

  sl.shooting_target = turtle
  ct.WindupTurtle(g, turtle)

  export.OpenWatch(g.gID)

  local friends = sl.surface.find_entities_filtered{area=u.GetBoostableAreaFromPosition(sl.position),
                                                    type={"fluid-turret", "electric-turret", "ammo-turret"},
                                                    force=sl.force}

  for _, f in pairs(friends) do
    cu.CreateRelationship(g, f)
  end
end


export.SearchlightRemoved = function(sl_unit_number, killed, g)
  if not g then
    g = storage.unum_to_g[sl_unit_number]
  end

  if not g then
    return
  end

  for pIndex, gAndGUI in pairs(storage.pIndexToGUI) do
    if gAndGUI[1] == g.gID then
      cgui.CloseSearchlightGUI(pIndex)
    end
  end

  -- Stuff gets a little more complicated because we have to deal
  -- with the map editor / other mods not firing events
  if not sl_unit_number then
    for lhs, rhs in pairs(storage.unum_to_g) do
      if rhs.gID == g.gID then
        storage.unum_to_g[lhs] = nil
      end
    end
  else
    storage.unum_to_g[sl_unit_number] = nil
  end

  -- Above for loop should have cleared out this unum,
  -- if the turtle was somehow invalidated
  if g.turtle.valid then
    storage.unum_to_g[g.turtle.unit_number] = nil
  end

  -- Likewise for this valid check
  if g.spotter and g.spotter.valid then
    storage.unum_to_g[g.spotter.unit_number] = nil
  end

  if g.spotter then
    g.spotter.destroy()
  end

  if g.signal and g.signal.valid then
    storage.unum_to_g[g.signal.unit_number] = nil
  end

  -- Preserve wire connections when killed by leaving a ghost
  if killed then
    g.signal.destructible = true
    g.signal.die()
  else
    g.signal.destroy()
  end

  g.turtle.destroy()


  local tIDs = r.popRelationLHS(storage.GestaltTunionRelations, g.gID)

  -- Turtle state should be locked into follow while we're tracking a foe
  if g.tState == ct.FOLLOW then
    r.removeRelationRHS(storage.FoeGestaltRelations, g.gID)
    cu.FoeGestaltRelationRemoved(g, tIDs)
  end

  for tID, _ in pairs(tIDs) do
    cu.GestaltRemoved(tID)
  end

  storage.gestalts[g.gID] = nil
  storage.check_power[g.gID] = nil

  -- storage.spotter_timeouts/animation_sync:
  -- Instead of iterating for a gID that might not even be in it
  -- so we can clean up any possible watch circle for this gestalt,
  -- we'll just check if our gestalt is still valid when that tick comes.
end


export.FoeFound = function(turtle, foe)
  -- If something's in a vehicle, target the driver instead of the vehicle
  local foeOrDriver = u.CheckEntityOrDriver(foe)
  if not foeOrDriver then
    return
  end

  local g = storage.unum_to_g[turtle.unit_number]
  if not g then
    return -- TODO Probably should do some kind of cleanup, idk how this happens
  end

  EnterAlarmMode(g, foe)
end


export.FoeSuspected = function(spotter)
  local g = storage.unum_to_g[spotter.unit_number]
  if not g then
    return
  end

  if not g.light.valid then
    export.SearchlightRemoved(nil, false, g)
    return
  end

  g.lastSpotted = game.tick
  export.OpenWatch(g.gID)

  if g.light.energy > 0 then
    -- Leave safe mode, start hunting for foes
    EnterWarnMode(g, nil)
  end
end


export.OpenWatch = function(gID)
  local tickToClose = game.tick + d.searchlightSafeTime
  -- Align to base_picture rotation so we transition smoothly
  tickToClose = tickToClose + (d.spinFactor - (tickToClose % d.spinFactor))
  tickToClose = tickToClose + (d.spinFactor * 0.25) - turnDelay

  if not storage.spotter_timeouts[tickToClose] then
    storage.spotter_timeouts[tickToClose] = {}
  end

  storage.spotter_timeouts[tickToClose][gID] = true
end


-- If our watch has expired with no foes in range, then go back to safe mode
export.CloseWatch = function(gIDs)
  local tick = game.tick

  for gID, _ in pairs(gIDs) do
    local g = storage.gestalts[gID]

    -- Check if our searchlight was destroyed in the ticks since the watch was opened
    if g and g.light.name == d.searchlightBaseName then

      if     not g.lastSpotted 
          or (tick - g.lastSpotted) >= d.searchlightSafeTime then
        local kastate = g.light.priority_targets[1] and true or false
        if g.light.energy > 0 and not kastate and not storage.kaglobal then
          EnterSafeModeSync(g)
        else
          -- If we're out of power or in keepalive, try again later
          export.OpenWatch(gID)
        end
      -- else
        -- Another watch-tick was already opened for whenever the last foe-spotting was
      end
    end
  end
end


export.SyncReady = function(gIDs)
  for _, gID in pairs(gIDs) do
    local g = storage.gestalts[gID]

    if g then
      EnterSafeMode(g)
    end
  end
end


-- If a searchlight has reached the desired orientation,
-- disable the spotlight effect from rendering on the spotter, which looks ugly
export.CheckSync = function(gIDs)
  for _, gID in pairs(gIDs) do
    local g = storage.gestalts[gID]

    if g then
      local light = g.light
      -- The light will be renabled in a few ticks in EnterSafeMode() by the spawn(), don't worry
      if light.orientation > 0.2 and light.orientation < 0.3 then
        light.disabled_by_script = true
      end
    end
  end
end


return export
