# EZGuard

Tank helper for Return of Reckoning. Protects the ally who needs Guard most, keeps a primary DPS assignment, and targets them when you use your guard ability.

## Commands

- `/ezguard` or `/ezg` — open settings
- Click the `[EZGuard]` chat link — open settings
- Ctrl-click guard ability — toggle enabled/disabled without using Guard

## Settings

| Setting | Description |
| --- | --- |
| Enabled | Master toggle |
| Auto Target | Keep the selected ally targeted; Guard still waits until that ally is the friendly target |
| Burn Effect | Glow guard button when a new guard candidate is available |
| Range Check | Use overhead map distance lookup (disable to skip map scan) |
| Selection log | Write Guard candidate and pick lines to `logs/uilog.log` |
| Guard Distance | Max range in feet (default 50) |
| Guard Assignment | Read-only display of the primary guardee, current guard, and selection reason |

## Version 1.38

- Clicking the `[EZGuard]` chat link opens the settings window
- Ctrl-click on Guard toggles EZGuard and no longer applies or removes Guard
- The Guard button checkbox stays checked only while EZGuard is enabled
- Guard switches wait for a clearer, longer-lasting need so a GCD is not spent on a weak swap

## Version 1.37

- A Guard press refreshes the intended ally from the current party, retargets them, and applies Guard only after they are the friendly target
- The same press path runs in normal and Auto Target mode, including when Guard is already on that ally
- Auto Target retargets as soon as the recommendation changes and checks the friendly target again on the Guard press
- Guard press lines in `logs/uilog.log` show the intended ally, the friendly target, and whether Guard was allowed to fire

## Version 1.36

- Guard selection uses damage pressure, projected health, and emergencies instead of hitpoint factors
- A primary guardee is chosen automatically, preferring an unguarded melee DPS, and restored when nobody else needs Guard more
- Party changes, range, and another tank's Guard can reassign the primary
- Config window shows the live Guard Assignment and no longer edits role weights

## Version 1.35

- Range Check caption uses the wide checkbox so "Range Check (map distance)" fits on one line

## Version 1.34

- Config General and Hitpoint Factors sit inside the window under the title bar

## Version 1.33

- Auto Target and click-to-guard never broadcast `TARGET_SELF` or select the player
- Empty friendly target is no longer treated as self
- Party and warband Guard targets use `GetGroupData` slot order
- Auto Target keeps retrying until the selected ally is the friendly target

## Version 1.32

- Settings window uses stock EA / CustomUI chrome instead of LibGUI / LibConfig
- Slash commands are `/ezguard` and `/ezg` to open settings
- Selection debug lines go to `logs/uilog.log` while Selection log is enabled

## Version 1.31

- While any in-range ally is taking damage, selection still considers every role with the danger score
- When nobody is taking damage, default back to a living DPS in range, preferably melee
- Prefer a DPS with no visible Guarded effect when group buffs can be read; unknown guard state is treated as unguarded
- Stay on the current DPS assignment while the party is stable

## Version 1.30

- Guard selection uses WarTriage-style danger score: missing HP, damage-rate urgency, role rank from the existing hitpoint factors, then lower HP, then closer distance
- Limited LOS check on the current friendly target with the career Guard / Save Da Runts ability
- Scenario HP merges `SCENARIO_PLAYER_HITS_UPDATED`
- Party/warband HP reads live member status
- Warband `TARGET_GROUP_MEMBER_n` slots skip self, matching current WarTriage

## Version 1.29

- Warband snapshot only builds own-party members (same filter as scenario)

## Version 1.28

- Re-apply guard button glow/check after hotbar slot changes (#19); clear the old button
- Keep `PLAYER_HOT_BAR_UPDATED` registered for tanks even when disabled
- Clamp guard distance to 1–150; reject `/ezg 0` and rebuild open settings after slash distance
- Scenario snapshot only keeps own-party members
- Unknown careers use DPS weight; selection no longer uses a fixed score seed
- Deploy: resolve `-Dest` via the PowerShell path API; refuse a repo nested under Dest; delete junction prune children without following them

## Version 1.27

- Equal HP×weight ties pick the closer player
- Skip untargetable warband/scenario candidates so a party member can still be selected
- Guard-button glow/overlay only updates when the applied state changes
- Map distance scan only looks up targetable names
- Slash: `toggle` / `on` / `off` / numeric distance
- Deploy script refuses the git clone, non-AddOns parents, and junction/symlink destinations

## Version 1.26

- Scenario/siege: fall through to warband/party when the scenario roster is empty; same-realm filter; `health` or `healthPercent`
- Self-target HP uses current/max percent (not raw hit points)
- Guard candidate selection uses the roster snapshot (not `GetNumGroupmates`)
- Auto-target throttle is actually applied; unused slash/hotbar leftovers removed
- ActionButton hooks install on addon init as well as `LOADING_END`

## Version 1.25

- Scenario/siege: map own-party slot into `pushPlayer` so `NewGuardTarget.index` is set when possible
- Burn Effect / Auto Target gate on resolvable name (`resolveTargetEvent`), not `index ~= 0` (#16)

## Version 1.24

- Settings UI Enable/Disable always syncs event handlers (`ApplyEnabledState`)
- Scenario snapshot passes career line id (Hitpoints Factors work again)
- Clear stale `NewGuardTarget` when leaving group
- Normalize numeric settings on SettingsChanged

## Version 1.23

- Nil-safe `GetBuffs` in guard-buff detection
- Auto-target broadcasts once per suggested ally (no tick spam)
- Warband self maps to `TARGET_SELF`; slot events match WarTriage
- `GROUP_STATUS_UPDATED` handler (was registered but missing)

## Version 1.22

- Map distance scan early-out (WarTriage 3.01 pattern)
- Group events mark dirty only; roster/distance work runs on 0.5s gate
- Cached guard hotbar slot (no 1-60 scan every tick)
- ActionButton hooks install on tank login only
- Settings migration preserves existing config (no wipe on upgrade)
- Warband/scenario roster parity with WarTriage snapshot paths
- Auto-target throttle (0.25s)

## Tank careers

Ironbreaker, Knight, Swordmaster, Blackguard, Chosen, Black Orc (Save Da Runts)
