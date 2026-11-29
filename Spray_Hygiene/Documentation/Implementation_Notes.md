# Spray & Hygiene — Implementation Notes

## Development build 1.1.0.0

The current development foundation includes:
- Four pure Lua gameplay models and validated configuration.
- Engine-independent server-gated state container.
- Sprayer-only specialization registration and per-vehicle XML save/load code.
- Server-side operating-time wear and calibration degradation after successful native spray processing.
- Savegame-specific persistence for host settings.
- Initial server-to-client state snapshot for newly connected clients.
- Incremental server-to-client state updates using the vehicle dirty-mask/update-stream callbacks.
- Bounded synchronization payloads for nozzle groups and residue entries.
- Client state is validated on receipt; clients never author authoritative gameplay state.
- Three timed cleaning stages: tank rinse, line flush and filter/nozzle cleaning.
- Server-authoritative action requests with ownership and balance checks; only the bounded action name crosses the network.
- Action progress persists with the vehicle and is replicated at most twice per second while active.
- Water-service and cleaning-agent costs are calculated and charged server-side without draining the native sprayer fill unit.
- Standalone model tests and runtime test plans.

## Network synchronization

The specialization allocates one vehicle dirty flag through `getNextDirtyFlag()`. When the server changes condition or calibration, it raises that flag with `raiseDirtyFlags()`. FS25 then invokes `onWriteUpdateStream` for relevant client connections; the client reads the update through `onReadUpdateStream`. The initial `onWriteStream`/`onReadStream` snapshot remains in place for joining clients.

The update stream sends a compact change marker first and writes the bounded state payload only when the specialization's dirty bit is present. It does not broadcast a full payload every frame. The server remains authoritative.

## Cleaning actions

The public FS25 event pattern serializes a network object reference plus bounded primitives and dispatches the request to the server. `AgriSystemsCleaningActionEvent` follows that pattern, while `requestAgriSystemsCleaningAction` independently resolves the caller farm, verifies it owns the sprayer, verifies funds and recomputes the action definition. It refuses spraying-time, concurrent and unknown actions.

The three stages deliberately affect separate compartments: tank rinse reduces tank residue, line flush reduces line residue, and filter/nozzle cleaning reduces filter residue. Costs represent purchased water-service and cleaning agent. A water source/fill-unit integration was not added because the current architecture has no verified, compatible water-source selection contract; this avoids inventing a source and preserves vanilla sprayer fill behaviour.

## Official API basis

The public GIANTS Developer Network FS25 LUADOC (Script v1.20.0.0) documents:
- Vehicle specialization callbacks `onWriteUpdateStream(streamId, connection, dirtyMask)` and `onReadUpdateStream(streamId, timestamp, connection)`.
- Dirty-mask checks using `bit32.band(dirtyMask, spec.dirtyFlag)`.
- Dirty-flag allocation through `self:getNextDirtyFlag()`.
- State invalidation through `self:raiseDirtyFlags(spec.dirtyFlag)`.
- Initial join snapshots through `onWriteStream`/`onReadStream`.
- `Event.new`, `NetworkUtil.writeNodeObject`/`readNodeObject`, client `sendEvent` and server `broadcastEvent` patterns for synchronized object events.
- `FSBaseMission:getMoney(farmId)` and `addMoney(amount, farmId, moneyType, ...)` for server-side balance/cost handling.

Reference: https://gdn.giants-software.com/documentation_scripting_fs25.php?category=78&class=672&version=script

## Explicit limitations

- No FS25 runtime or dedicated-server test has been performed for the new update-stream callbacks.
- Registration hook, callback order, save/reload and network behavior need validation against the installed game patch and other mods.
- Wear currently uses successful operating time, not measured hectares or nozzle-specific flow.
- Cleaning actions have not been run in an actual FS25 singleplayer or multiplayer session; event dispatch, owner lookup, money bookkeeping, save/reload, late join and GUI interaction remain runtime gates.
- Residue accumulation from real product switching/spraying is not connected yet; actions currently clean persisted/model residue only.
- Drift and field contamination are not connected to engine callbacks.
- Farmland contamination is not yet persisted to a mission-level savegame file.
- Native spray application, fill consumption and work-area parameters remain untouched.

## Safety boundary

Never override Sprayer or ExtendedSprayer processing, deduct fill, or mutate workAreaParameters. The server owns simulation and persistence. Clients only receive the initial snapshot and server-authoritative dirty-state updates.

## Next implementation gate

Run SP and a two-client dedicated-server test: verify action buttons, unauthorized request rejection, funds/cost booking, active-action save/reload, late join, completion residue reduction, and unchanged native fill/work-area behaviour. After that, continue with verified residue accumulation and mission-level farmland contamination persistence.
