# Test log — Logistic Memory Units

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
