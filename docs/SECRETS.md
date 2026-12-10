# Secret values: what the client hides from add-ons, and how the strip carries each

The client gives an add-on some values as **secrets**: the add-on holds the value but cannot compare it, index it,
do arithmetic on it or test it. It may still hand the value to a few display functions, and the client draws it.
The strip carries a secret that way: a square whose colour, or a bar whose length, the client sets from the value,
and the reader measures the pixels. The add-on passes the value through untouched and never knows it.

Sources: the client's API documentation (`Interface/AddOns/Blizzard_APIDocumentationGenerated` in the public
forever-branch UI source mirror `Ketho/wow-ui-source-forever`, commit e52e9b1 of 5 Dec 2026), and the measurements
in this repository (`plan/05`, P2, P5 and P7; `plan/01`). The documentation says what may be secret; only a live
read says what is secret on this client and when. Update this file when a probe or a live read settles a row.

## 1. The client's marks

| Mark on a function | What it means for an add-on |
|---|---|
| `SecretReturns` | Its values are secret to an add-on, always. |
| `SecretWhenUnit…Restricted` (Stats, Identity, Aura, Power, PowerMax, HealthMax, SpellCast, ThreatState, ThreatValues, Comparison, Possession) | Secret while the client restricts that kind of unit data. Measured: most in combat; health and power out of combat too. |
| `SecretWhenCooldownsRestricted`, `SecretWhenInCombat`, `SecretWhenTotemSlotSecret` | Secret in those states. |
| `SecretWhenCurveSecret` | The colour from a curve is secret when the input is. |
| `SecretArguments = "AllowedWhenTainted"` | An add-on may pass a secret to it. These are the only ways to the screen. |
| `SecretArguments = "AllowedWhenUntainted"` | Only the client's own code may pass a secret; an add-on that does gets an error. |

The functions an add-on may pass a secret to, by kind:

- **A square's colour**: a texture's `SetColorTexture`, `SetVertexColor`, `SetVertexColorFromBoolean`,
  `SetAlphaFromBoolean`; `C_CurveUtil.EvaluateColorFromBoolean` and `EvaluateColorValueFromBoolean`.
- **A colour from the client's own curve call**: `UnitHealthPercent(unit, usePredicted, curve)`,
  `UnitPowerPercent(…, curve)`, `C_UnitAuras.GetAuraDispelTypeColor(unit, auraInstanceID, curve)`. The curve is
  made once with plain points; the client evaluates it on the secret.
- **A bar's length**: a status bar's `SetMinMaxValues` and `SetValue`.
- **Text**: a font string's `SetText` and `SetFormattedText` (a reader would need to read text: not used).

Not a way for an add-on: `curve:Evaluate(x)` with a secret `x` (AllowedWhenUntainted), and a status bar's
`SetTimerDuration` (AllowedWhenUntainted; whether a duration object counts as a secret argument is open).

## 2. The values a fight needs

"Probe" names the candidate of `/hlink probe paint` (`HelloLink/Paint.lua`; `plan/01` section 28) that tries the
row's way to the screen. "–" in that column: not needed yet, or no way known.

| Value | Call | Client's mark | Measured here | The strip now | Way to the screen | Probe |
|---|---|---|---|---|---|---|
| Health, per cent | `UnitHealthPercent` with a curve | SecretReturns | Secret always, also out of combat (P2) | **Carried**: level squares (`docs/STRIP.md` section 4) for player, target, pet, target of target, party1 to party4 | Colour from the client's curve; within 1 per cent of a bar (P7) | – |
| Power, per cent | `UnitPowerPercent` with a curve | SecretWhenUnitPowerRestricted | Secret always (P2) | **Carried**: the player's level squares | As above | – |
| Health in hit points, missing | `UnitHealth`, `UnitHealthMissing` | SecretReturns | Secret always (P2) | Not carried | A bar's length, against a fixed full bar | `health missing` |
| Maximum health (not player, pet) | `UnitHealthMax` | SecretWhenUnitHealthMaxRestricted | Secret (P2) | Not carried | A bar's maximum | – |
| Heals coming, absorbs | `UnitGetIncomingHeals`, `UnitGetTotalAbsorbs`, `UnitGetTotalHealAbsorbs` | SecretReturns | Not measured | Not carried | A bar's length | `heals coming` |
| A party member in range | `UnitInRange` | SecretReturns | Not measured (a target's range was secret, 0.8.3) | Not carried | A square from the boolean | `range, vertex colour`; `range, colour` |
| A spell in range | `C_Spell.IsSpellInRange` | none | A button's range read in combat (0.8.3) | Party section's heal range bit, with a known bit | Plain read | – (`plan/01` section 26) |
| Distance | `UnitDistanceSquared` | none | Not measured | Not carried | Plain read if not secret; else a bar | `distance` |
| Interaction distances | `CheckInteractDistance` | none | Not measured on a party member | Party section's 28 and 10 yard bits | Plain read | – (section 26) |
| Threat state | `UnitThreatSituation` | SecretWhenUnitThreatStateRestricted | The mouseover's secret in combat (0.8.2) | Party section's aggro bit, with a known bit | A bar of 0 to 3 | `threat` |
| Threat values | `UnitDetailedThreatSituation`, `UnitThreatPercentageOfLead` | SecretWhenUnitThreatValuesRestricted | Readable once on the mob's list (P2 again) | The pet's threat (format 2) | Plain read | – |
| Dead or ghost, connected | `UnitIsDeadOrGhost`, `UnitIsConnected` | none | Dead read (P2) | Party section's bits 1 and 2 | Plain read | – (section 26) |
| Aura data (name, dispel type, time) | `C_UnitAuras.GetAuraDataByIndex` and the like | SecretWhenUnitAuraRestricted | In combat the call fails: "Auras cannot be accessed when secret while tainted" (0.8.3) | Party section's aura byte, out of combat only (known bit 128) | The dispel type: a colour from `GetAuraDispelTypeColor`; a buff's presence: open | `dispel colour` |
| Aura instance ids | `C_UnitAuras.GetUnitAuraInstanceIDs` | none (needs aura access) | Not measured | Not used | Plain read, feeds the dispel colour | `dispel colour` (its reads) |
| A unit's cast | `UnitCastingInfo`, `UnitChannelInfo` | SecretWhenUnitSpellCastRestricted | The player's cast read (P2) | The state flag "casting" (the player) | Plain read for the player | – |
| A unit's cast, as time | `UnitCastingDuration` | SecretReturns | Not measured | Not carried | A timer bar (may be refused) | `cast` |
| Speed | `GetUnitSpeed` | SecretWhenUnitStatsRestricted | Secret in combat (0.8.3) | Speed section, absent in combat | A bar's length | – (on the walk session's request) |
| Cooldowns | `C_Spell.GetSpellCooldown` and the like | SecretWhenCooldownsRestricted | Start, duration, counts secret in combat; `isActive`, `isOnGCD` read (0.8.3) | Not carried | Not known | – |
| Identity (GUID, name, class) | `UnitGUID`, `UnitName`, `UnitClass`, … | SecretWhenUnitIdentityRestricted | The target's name read in combat (P2) | Target and soft sections; follow by GUID | Plain read | – |
| Same unit | `UnitIsUnit` | SecretWhenUnitComparisonRestricted | Not measured | Not used | Not known | – |
| Stats (attack power, crit, …) | `UnitStat`, `GetCritChance`, … | SecretWhenUnitStatsRestricted | The `combat` probe run says which (`plan/05`) | HelloForever's snapshot, out of combat | – | – |
| Raid marker, combat text, damage meter, totems | `GetRaidTargetIndex`, `C_CombatText`, `C_DamageMeter`, `GetTotemInfo` | SecretReturns, SecretWhenInCombat, SecretWhenTotemSlotSecret | Not measured | Not carried | – | – |

## 3. Next

After `plan/01` section 28: each candidate that paints right moves into the strip as squares or bars with a fixed
place (a format change: `docs/STRIP.md` and the reader), and its row here says "Carried". A candidate that the client
refuses stays "Not carried" with the error the probe kept.
