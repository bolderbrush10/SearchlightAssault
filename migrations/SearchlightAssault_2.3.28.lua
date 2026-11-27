for _, p in pairs(game.players) do
  if p.gui and p.gui.relative then
    for _, child in pairs(p.gui.relative.children) do
      if child.valid and child.anchor and child.anchor.gui 
         and child.anchor.gui == defines.relative_gui_type.turret_gui then
        -- Compatability fix for the Turret Blacklist mod
        child.destroy() -- Hopefully other mods don't mind this?
      end
    end
  end
end