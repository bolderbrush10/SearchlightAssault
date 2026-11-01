local copy = {}

for tID, tu in pairs(storage.boosted_to_tunion) do
  copy[tu.tuID] = tu
  tu.turret.disabled_by_script = false
end

storage.boosted_to_tunion = copy