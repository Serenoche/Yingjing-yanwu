local Combo = {}

function Combo.open(stage, actors, entry, scene)
    if stage.cooperation ~= "tieyu" then return end

    -- These encounters spawn standalone actors with no verified native MobDomain.
    -- Keep the normal challenge engagement without creating an actor-owned MobGroup.
    print(("[PBZTieYuCombo] domain fallback target=%s scene=%s actors=%d mode=independent-ai reason=no-verified-mob-domain\n")
        :format(entry, scene, #actors))
end

return Combo
