local Config = { recoveryDelay = 2 }

function Config.isActive(palace)
    return palace ~= nil and palace.tier ~= nil and palace.tier.id == "mingzhu"
end

return Config
