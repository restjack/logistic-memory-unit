# Test log — Logistic Memory Units

## 0.2.2 — 2026-12-24, headless server only

Factorio 2.1.28, plus 2.1.14 where noted. A rig mod built one unit of each kind, 200 robots and power.

| Check | Result |
|---|---|
| Loads without Memory Storage, on 2.1.28 and 2.1.14 | PASS |
| Loads with Memory Storage (Continued) 1.6.12 | PASS |
| Loads with the original Memory Storage 1.6.8, its `factorio_version` changed to 2.1 for the test | PASS |
| Save from 0.2.1 with filled and empty units loads, contents unchanged, with and without Memory Storage | PASS |
| Open handler and insert button, real code with a stand-in player; sprite and style names checked by the engine | PASS, and 0.2.1 gives `Unknown sprite "bulk-insert"` in the same check |
| 400 coal offered and no unit holds coal | PASS: no robot takes it. On 0.2.1 all 200 robots end up stuck in the air with coal |
| Storage filter on an empty unit | none until the first item; a filter set by hand is kept and obeyed |
| Storage filter changed or cleared by hand on a unit with an item | put back within a second |
| Quality: unit holding rare steel | filter is rare steel |
| Quality mod switched off | PASS, unit continues at normal quality |
| Stored item removed by a mod change | PASS, unit becomes empty. 0.2.1 stops with an error |
| Stored item renamed by a migration | PASS, contents kept |

Not tested: the panel as it looks in the real game, real clicks, multiplayer with players connected.

Known and unchanged: pasting settings from an empty unit clears the slot filters of a filled one. The storage
filter still keeps robots right, but an inserter could then add another item.

## 0.2.0 — 2026-08-10, Eli's live game (forks enabled, originals disabled)

| Check | Result |
|---|---|
| Technology researchable | **PASS** — sits after Memory Units with Memory Storage (Continued) installed |
| Recipe craftable (vanilla ingredients) | **PASS** |
| Circuit output reads the true total | pending |
| Passive provider under bot load | pending on 0.2.0 (passed on 0.1.0) |
| Storage variant as a deconstruction sink | pending on 0.2.0 |
| Buffer / requester logistic requests | pending on 0.2.0 |
| Power cut stops item movement | not tested |
| Mine → replace a loaded unit | not tested |

Everything player-facing changed between 0.1.0 and 0.2.0 — the recipe became vanilla-only, the technology
moved, and the combinator is new — so 0.1.0 results do not carry over and are not counted above.

### Headless, before it reached the game

| Check | Result |
|---|---|
| Loads standalone, with no memory-unit mod present | PASS |
| Loads beside both forks, technology resolves to `memory-unit` prerequisite | PASS |
| Recipe contains no `memory-unit` ingredient | PASS |
| Circuit signal carries the **full** total, not just the visible part | PASS — visible 27000, signal 30000 |

That last one matters beyond the circuit network: the signal is the only copy of the stored amount that
lives outside this mod's own `storage`, so it is what would make the mod recoverable if it were ever
renamed. A signal carrying only the visible portion would look fine on a lamp and be useless as a
recovery channel — which is why it is asserted against a unit deliberately filled past its buffer.
