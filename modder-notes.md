## Current Task:

TODO Other mods are stuffing like a dozen trigger target masks and collision layers into the attack_prototypes
     of my entities, and this has broken the spotter in some cases. 
     WaterTurrets-revived seems to have just been the straw that broke the camel's back...

TODO Setting operable to false/whatever doesn't effect players in editor.
     That's probably for the best, so they can mess with flags and stuff.
     We should probably just check if the player is in editor mode,
     then move the GUI out of the way or something.

TODO An entity that has been marked for deconstruction was still able to get boosted and then un-marked for deconstruction... 
     I fixed that real quick, but I still need to figure out what to do about marked for upgrades etc

TODO Look into using "fast_replaceable_group" in the prototype stage
     between regular and boosted versions of turrets, various searchlights, etc

TODO Decals now support draw_as_light and draw_as_glow 
    Did this fix draw as glow for beams??

TODO Do a more thorough pass for blueprints

TODO New blueprint system: https://forums.factorio.com/viewtopic.php?p=661598#p661598

TODO Target tracking tends to break, requiring searchlights to be rebuilt,
     even though the searchlight has started targeting a foe instead of the turtle..
     Not often, but not never

TODO Gui is showing stale values for a newly built searchlight, based on some old searchlight I built i guess

TODO The graphics_set base_visualization is loading each of my layers pointing north..
	   But energy_glow_animation points east...
	   Can we get a min viable mod to show this repro from old vs new factorio versions?

TODO fix searchlight spotlight's rotation when targeting enemies run around (bug?)
		 it also affects the light at the base of the turret... bug report / min viable demo?

TODO quality in searchlights, quality for boosted prototype generation
    - Added LuaEntityPrototype::quality_affects_supply_area_distance, LuaEntityPrototype::quality_affects_inventory_size, LuaEntityPrototype::quality_affects_capacity, LuaEntityPrototype::quality_affects_energy_usage reads.
    - Added LuaEntityPrototype::crafting_speed_quality_multiplier, LuaEntityPrototype::energy_usage_quality_multiplier, LuaEntityPrototype::module_slots_quality_bonus reads.

TODO checkout placeable_position_visualization / StatelessVisualisation

TODO tile blocked graphic doesn't match regular turrets when trying to build over a searchlight

TODO Whatever we doing before to cleanup blueprints so they always have the base version of a searchlight isn't working anymore

TODO  CTRL+X drag looses wires

TODO A feature to click to set a patrol area would be really nice.. Maybe a blueprint-like tool?

TODO Added LuaEntity::flip.

TODO searchlight should probably freeze on aquilo

TODO Fix all the unused prototype warnings

TODO scrollwheel on a number box increments/decrements it
     - Nest textboxes in a scrollpane with hidden slider bar?
     - Read LinkedGameControl zoom-in / scroll-tooltip-up?


TODO - Added LuaEntity::get_signals_changed().
     - Fixed that enabling light occlusion disabled light rendering for all blend modes except "normal" (premultiplied alpha) blending. (https://forums.factorio.com/132555 and https://forums.factorio.com/135903)
     - Removed LuaPlayer::spectator because it did nothing.
     - LuaPlayer::opened supports LuaRecord. on_gui_opened and on_gui_closed provide record when opening records.
     - Added LuaRenderObject::animation_frame read/write and the animation_frame parameter to LuaRendering::draw_animation.
      ^ This is a BIG ONE. How close are we to being able to wipe out the safe-mode sync turret spin function?
     - Fixed that script rendering using 'use_target_orientation' on units didn't follow the visual orientation.
      ^ Did this affect anything we were doing?