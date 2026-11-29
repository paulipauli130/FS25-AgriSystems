AgriSystemsSprayHygiene = AgriSystemsSprayHygiene or {}
AgriSystemsSprayHygiene.SprayerCleaning = {}

local Cleaning = AgriSystemsSprayHygiene.SprayerCleaning
local COMPARTMENTS = {"tank", "lines", "filters"}
local ACTIONS = {
    rinseTank = {compartment = "tank", effectivenessKey = "rinseEffectiveness"},
    flushLines = {compartment = "lines", effectivenessKey = "flushEffectiveness"},
    cleanFilters = {compartment = "filters", effectivenessKey = "filterEffectiveness"}
}

local function clamp(value, minimum, maximum, fallback)
    if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
        return fallback
    end

    return math.max(minimum, math.min(maximum, value))
end

local function copyResidues(source)
    local result = {}
    if type(source) ~= "table" then
        return result
    end

    for productClass, amount in pairs(source) do
        if type(productClass) == "string" and productClass ~= "" then
            result[productClass] = clamp(amount, 0, 1, 0)
        end
    end

    return result
end

function Cleaning.createState()
    return {
        residues = {
            tank = {},
            lines = {},
            filters = {}
        },
        activeAction = nil
    }
end

function Cleaning.validateState(candidate)
    local state = Cleaning.createState()
    if type(candidate) ~= "table" or type(candidate.residues) ~= "table" then
        return state
    end

    for _, compartment in ipairs(COMPARTMENTS) do
        state.residues[compartment] = copyResidues(candidate.residues[compartment])
    end
    if type(candidate.activeAction) == "table" and ACTIONS[candidate.activeAction.name] ~= nil then
        state.activeAction = {
            name = candidate.activeAction.name,
            remainingMs = math.floor(clamp(candidate.activeAction.remainingMs, 0, 600000, 0)),
            durationMs = math.floor(clamp(candidate.activeAction.durationMs, 1, 600000, 1)),
            farmId = math.floor(clamp(candidate.activeAction.farmId, 0, 65535, 0))
        }
    end

    return state
end

function Cleaning.getActionNames()
    return {"rinseTank", "flushLines", "cleanFilters"}
end

function Cleaning.getActionDefinition(actionName, config)
    local action = ACTIONS[actionName]
    local cleaning = type(config) == "table" and config.cleaning or nil
    if action == nil or type(cleaning) ~= "table" then
        return nil
    end

    local durationKey = actionName .. "DurationMs"
    local waterKey = actionName .. "WaterLiters"
    local agentKey = actionName .. "AgentCost"
    return {
        name = actionName,
        compartment = action.compartment,
        effectiveness = clamp(cleaning[action.effectivenessKey], 0, 1, 0),
        durationMs = math.floor(clamp(cleaning[durationKey], 1000, 600000, 1000)),
        waterLiters = clamp(cleaning[waterKey], 0, 10000, 0),
        agentCost = clamp(cleaning[agentKey], 0, 100000, 0),
        waterCostPerLiter = clamp(cleaning.waterCostPerLiter, 0, 100, 0)
    }
end

function Cleaning.getActionCost(action)
    if type(action) ~= "table" then return 0 end
    return math.max(0, (action.waterLiters or 0) * (action.waterCostPerLiter or 0) + (action.agentCost or 0))
end

function Cleaning.startAction(state, actionName, config, farmId)
    local result = Cleaning.validateState(state)
    if result.activeAction ~= nil then return result, nil end
    local action = Cleaning.getActionDefinition(actionName, config)
    if action == nil then return result, nil end
    result.activeAction = {
        name = action.name,
        remainingMs = action.durationMs,
        durationMs = action.durationMs,
        farmId = math.floor(clamp(farmId, 0, 65535, 0))
    }
    return result, action
end

function Cleaning.advanceAction(state, elapsedMs, config)
    local result = Cleaning.validateState(state)
    local active = result.activeAction
    if active == nil then return result, nil end
    active.remainingMs = math.max(0, active.remainingMs - math.floor(clamp(elapsedMs, 0, 60000, 0)))
    if active.remainingMs > 0 then return result, nil end

    local action = Cleaning.getActionDefinition(active.name, config)
    result.activeAction = nil
    if action ~= nil then
        result = Cleaning.cleanCompartment(result, action.compartment, action.effectiveness)
    end
    return result, action
end

function Cleaning.addResidue(state, compartment, productClass, amount)
    local result = Cleaning.validateState(state)
    if result.residues[compartment] == nil or type(productClass) ~= "string" or productClass == "" then
        return result
    end

    local addition = clamp(amount, 0, 1, 0)
    local previous = result.residues[compartment][productClass] or 0
    result.residues[compartment][productClass] = math.min(1, previous + addition)
    return result
end

function Cleaning.cleanCompartment(state, compartment, effectiveness)
    local result = Cleaning.validateState(state)
    local residues = result.residues[compartment]
    if residues == nil then
        return result
    end

    local factor = clamp(effectiveness, 0, 1, 0)
    for productClass, amount in pairs(residues) do
        local remaining = amount * (1 - factor)
        residues[productClass] = remaining < 0.0001 and 0 or remaining
    end

    return result
end

function Cleaning.getCarryOver(state, targetClass, compatibility)
    local result = Cleaning.validateState(state)
    if type(targetClass) ~= "string" or type(compatibility) ~= "table" then
        return 0
    end

    local total = 0
    for _, compartment in ipairs(COMPARTMENTS) do
        for sourceClass, residue in pairs(result.residues[compartment]) do
            local sourceRules = compatibility[sourceClass]
            local coefficient = type(sourceRules) == "table" and sourceRules[targetClass] or nil
            total = total + residue * clamp(coefficient, 0, 1, 0)
        end
    end

    return math.min(1, total)
end

function Cleaning.getTotalResidue(state)
    local result = Cleaning.validateState(state)
    local total = 0

    for _, compartment in ipairs(COMPARTMENTS) do
        for _, amount in pairs(result.residues[compartment]) do
            total = total + amount
        end
    end

    return total
end
