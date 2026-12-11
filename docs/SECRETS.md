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
| `SecretWhenCurveSecret` | The value it gives through a curve can be secret (the mark's own condition is the client's). |
| `SecretArguments = "AllowedWhenTainted"` | An add-on may pass a secret argument to it. |
| `SecretArguments = "AllowedWhenUntainted"` | Only the client's own code may pass a **secret argument**. An add-on may still call it with plain arguments; a secret argument from an add-on is refused. One exception: `issecretvalue` has this mark, but its argument is a `LuaValueReference`, a reference to the value it tests, so an add-on may pass it a secret (this repo does, at every guard). |

The functions an add-on may pass a secret to, by kind:

- **A square's colour**: a texture's `SetColorTexture`, `SetVertexColor`, `SetVertexColorFromBoolean`,
  `SetAlphaFromBoolean`; `C_CurveUtil.EvaluateColorFromBoolean` and `EvaluateColorValueFromBoolean`.
- **A display value from data the client holds** (these are not functions that take a secret; they are listed here because they give one to the functions above): `UnitHealthPercent(unit, usePredicted, curve)`,
  `UnitPowerPercent(…, curve)` and `C_UnitAuras.GetAuraDispelTypeColor(unit, auraInstanceID, curve)`. These do not
  take a secret argument (they are marked AllowedWhenUntainted): the add-on passes plain arguments (a unit, a curve
  made once with plain points, an aura instance id) and the client computes the colour from the data it keeps
  secret. The colour may come back secret (SecretWhenCurveSecret); its parts then go to `SetColorTexture` as above.
  `GetAuraDispelTypeColor` also carries SecretWhenUnitAuraRestricted, and needs aura access and a valid aura instance.
- **A bar's length**: a status bar's `SetMinMaxValues` and `SetValue`.
- **Text**: a font string's `SetText` and `SetFormattedText` (a reader would need to read text: not used).

Not a way for an add-on: `curve:Evaluate(x)` with a secret `x` (AllowedWhenUntainted), and a status bar's
`SetTimerDuration` (AllowedWhenUntainted; whether a duration object counts as a secret argument is open).

## 2. The values a fight needs

"Probe" names the candidate of `/hlink probe paint` (`HelloLink/Paint.lua`; `plan/01` section 28) that tries the
row's way to the screen, for each of twelve units: player, pet, party1 to party4, partypet1 to partypet4, target and
target's target (a unit that is not there is not counted). "–" in that column: not needed yet, or no way known.

| Value | Call | Client's mark | Measured here | The strip now | Way to the screen | Probe |
|---|---|---|---|---|---|---|
| Health, per cent | `UnitHealthPercent` with a curve | SecretReturns, SecretWhenCurveSecret | `UnitHealth` secret in every sample, also out of combat (P2); `UnitHealthPercent` without a curve secret (P2 again); the colour from a curve read within 1 per cent of a bar (P7). Whether the colour object itself is secret: not recorded | **Carried**: level squares (`docs/STRIP.md` section 4) for player, target, pet, target of target, party1 to party4 | Colour from the client's curve | `health` (raw, against its maximum) |
| Power, per cent | `UnitPowerPercent` with a curve | SecretWhenUnitPowerRestricted, SecretWhenCurveSecret | `UnitPower` secret in every sample (P2); the colour from a curve read right (P7) | **Carried**: the player's level squares | As above | `power` (raw, against its maximum) |
| Health in hit points, missing | `UnitHealth`, `UnitHealthMissing` | SecretReturns | `UnitHealth` secret in every sample (P2). Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): `UnitHealth` and `UnitHealthMissing` secret for every unit, in and out of combat; drawn as bars, no draw failure counted; in one frame in combat the bars agree with the game's frames (the pet's missing health about 1,040 of 2,000 against 1,042 on its frame; the target's about 1,940 against 1,942) | Not carried | A bar's length, against a fixed full bar | `health`; `health missing` |
| Maximum health (not player, pet) | `UnitHealthMax` | SecretWhenUnitHealthMaxRestricted | Secret (P2). Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): in combat the target's maximum secret in every read; out of combat plain in 94 of 2,729 reads; the player's and the pet's plain. A bar against the secret maximum drew; in one frame the target's health 57 per cent against 57 on its frame | Not carried | A bar's maximum | `health` (its maximum) |
| Heals coming, absorbs | `UnitGetIncomingHeals`, `UnitGetTotalAbsorbs`, `UnitGetTotalHealAbsorbs` | SecretReturns | Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): `UnitGetIncomingHeals` secret for the player and the pet; for the target nil in all 1,690 reads in combat, for the target's target nil in 11 of 1,439; `UnitGetTotalAbsorbs` secret for every unit. The counts give the kinds and that the draws were not refused; the one frame checked shows no heal or absorb fill, so the lengths are not checked. `UnitGetTotalHealAbsorbs`: not measured | Not carried | A bar's length | `heals coming`; `absorbs` |
| A party member in range | `UnitInRange` (in range, and whether the range was checked) | SecretReturns | Not measured (a target's range was secret, 0.8.3). Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): `UnitInRange` and its checked flag both secret for every unit (no party member); drawn as squares, no draw failure counted; the colours not checked | Not carried | A square from each boolean | `range, vertex colour`; `range, colour`; `range checked` |
| A spell in range | `C_Spell.IsSpellInRange` | none | Read in combat on a hostile target: true, false or nil by spell (`plan/05` section 31, 30 Nov 2026); not measured on a party member | Party section's heal range bit, with a known bit | Plain read | – (`plan/01` section 26) |
| Distance | `UnitDistanceSquared` (yards squared, and whether it was checked) | none | Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): a plain number for every unit. Checked in 2,146 of 6,585 reads in combat (the player always, the target's target in 418 of 1,439) and 5,703 of 14,316 out of combat (all the player's); never the pet or the target. An unchecked number means nothing | Not carried | Plain read if not secret; else a bar, with the checked flag as a square | `distance`; `distance checked` |
| Interaction distances | `CheckInteractDistance` | none | Read in combat on a hostile plate (`plan/05` section 31, 30 Nov 2026); not measured on a party member. Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): `CheckInteractDistance(unit, 4)` plain in combat: true in 1,316 of 1,690 reads of the target. The client's answer only: no distance was measured apart | Party section's 28 and 10 yard bits | Plain read | `interact 28 yd` (read only); section 26 |
| Threat state | `UnitThreatSituation` | SecretWhenUnitThreatStateRestricted | The mouseover's secret in combat (0.8.2). Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): `UnitThreatSituation` in combat, for the player and the pet: a plain number, or nil (the player 260 of 1,728, the pet 535); against the target likewise. Through the `targettarget` token: plain alone; against the target secret in 1,356 reads and nil in 83. Nil in every read out of combat. Party units: not measured | Party section's aggro bit, with a known bit; **Carried** since HelloLink 0.23.1.13: the threat section (`docs/STRIP.md`, id 14) | A bar of 0 to 3 | `threat`; `threat on target` |
| Threat values | `UnitDetailedThreatSituation`, `UnitThreatPercentageOfLead` | SecretWhenUnitThreatValuesRestricted | `UnitDetailedThreatSituation` for the player and the pet: readable once the unit is on the mob's list (`plan/05`, P2 again). `UnitThreatPercentageOfLead`: not measured. Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): the third value (scaled per cent), in combat: plain or nil for the player and the pet; through the `targettarget` token secret (1,356) or nil (83). `UnitThreatPercentageOfLead`: not measured | The player's and the pet's threat per cent on the target, 0 to 100 (`docs/STRIP.md`, the `threat` block, id 14); **Carried** since HelloLink 0.23.1.13: the threat section (`docs/STRIP.md`, id 14) | Plain read | `threat per cent` |
| Dead or ghost, connected | `UnitIsDeadOrGhost`, `UnitIsConnected` | none | Dead read (P2). Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): both plain in combat | Party section's bits 1 and 2 | Plain read | `dead`; `connected` (read only); section 26 |
| Aura data (name, dispel type, time) | `C_UnitAuras.GetAuraDataByIndex` and the like | SecretWhenUnitAuraRestricted | In combat the call fails: "Auras cannot be accessed when secret while tainted" (0.8.3). Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): in combat `GetUnitAuraInstanceIDs` failed in every read, for every unit ("Auras cannot be accessed when secret while tainted"); out of combat a debuff's colour drew 1,663 times (the player 647, the pet 753, the target 212, the target's target 51). The dispel filter (`HARMFUL\|RAID`) gave no id in all 14,316 reads out of combat | Party section's aura byte, out of combat only (known bit 128) | The dispel type: a colour from `GetAuraDispelTypeColor`; a buff's presence: open | `dispel colour` (a debuff the player can dispel); `debuff colour` (any debuff) |
| Aura instance ids | `C_UnitAuras.GetUnitAuraInstanceIDs` | none (needs aura access) | Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): out of combat a plain number for the first debuff (1,663 reads) or none; in combat the call failed in every read, as above | Not used | Plain read, feeds the dispel colour | `dispel colour`, `debuff colour` (their reads) |
| A unit's cast | `UnitCastingInfo`, `UnitChannelInfo` | SecretWhenUnitSpellCastRestricted | The player's cast read (P2) | The state flag "casting" (the player) | Plain read for the player | – (`cast` and `channel` give its time) |
| A unit's cast, as time | `UnitCastingDuration`, `UnitChannelDuration` | SecretReturns (`UnitCastingDuration` only; `UnitChannelDuration` has no SecretReturns mark) | Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): both give an object (`userdata`) while a cast or channel runs, nil otherwise; `SetTimerDuration` took it with no draw failure counted, in combat too; the bar's run not checked | Not carried | A timer bar (may be refused) | `cast`; `channel` (`UnitChannelDuration`) |
| Speed | `GetUnitSpeed` | SecretWhenUnitStatsRestricted | Secret in combat (0.8.3). Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): plain out of combat, secret in combat for every unit; drawn as a bar, no draw failure counted | Speed section, absent in combat | A bar's length | `speed` |
| Cooldowns | `C_Spell.GetSpellCooldown` and the like | SecretWhenCooldownsRestricted | Start, duration, counts secret in combat; `isActive`, `isOnGCD` read (0.8.3) | Not carried | Not known | – |
| Identity (GUID, name, class) | `UnitGUID`, `UnitName`, `UnitClass`, … | SecretWhenUnitIdentityRestricted; `UnitName` SecretWhenUnitNameIdentityRestricted | The target's name read in every sample, in combat too (P2) | Target and soft sections; follow by GUID | Plain read | – |
| Same unit | `UnitIsUnit` | SecretWhenUnitComparisonRestricted | Whether the target's target is the player read, in a fight (P2 again). Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): `UnitIsUnit("targettarget", unit)` plain in combat for every unit: true for the pet in 938 reads and for the player in 418; in one frame the square is green on the pet's row while the game shows the pet as the mob's target | The target's flags; **Carried** since HelloLink 0.23.1.13: the threat section (`docs/STRIP.md`, id 14) | Plain read | `mob's target` (`UnitIsUnit("targettarget", unit)`) |
| Stats (attack power, crit, …) | `UnitStat`, `GetCritChance`, … | SecretWhenUnitStatsRestricted | Not recorded yet (`plan/01`, the sheet check) | HelloForever's snapshot, out of combat | – | – |
| Raid marker, combat text, damage meter, totems | `GetRaidTargetIndex`, `C_CombatText`, `C_DamageMeter`, `GetTotemInfo` | SecretReturns, SecretWhenInCombat, SecretWhenTotemSlotSecret | Not measured | Not carried | – | – |

## 3. Next

The first run (10 Dec 2026, `plan/01` section 28, solo, so no party member): in combat, for the player and the pet,
the mob's target (`UnitIsUnit("targettarget", unit)`) and dead read plain, and so does the client's answer to
`CheckInteractDistance(unit, 4)` (true for the target in 1,316 of 1,690 reads; no distance was measured apart). Threat
state (`UnitThreatSituation(unit)`, and against the target) and threat per cent read plain or nil for the player and
the pet. Through the `targettarget` token, `UnitThreatSituation` alone read plain (1,356) or nil (83), but both calls
against the target read secret (1,356) or nil (83). These can go into the strip as plain values with a known bit that
stays clear for nil and for secret; why a read is nil was not checked. Party units stay open until a run with a party member. Health missing drew and agrees with the
game's frames in one frame; heals coming and absorbs drew with no refusal, their lengths not yet checked.

Party members, from the sources (11 Dec 2026, on the owner's word to work without a live test;
`docs/specs/685.md`, A5, "Answers from the sources"). In combat, dead, connected, spell range and the interaction
distances have no secret mark, so they are plain. The threat state against the target is "generally not secret"
(the wiki). The maximum health is plain: a party member is player-controlled. Health in hit points and
`UnitInRange` stay secret. The cast stays secret, but for a spell the client flags never secret. The solo probe's
aura reads failed in combat; a spell may be flagged never secret (the wiki), so that is not every aura. HelloLink
makes no aura scan in combat, so the strip gives a party member's debuffs out of combat only. These come from the marks and the
wiki; no live read of a party member confirms them yet. The rows of section 2 give the measured
values only.

After `plan/01` section 28: each candidate that paints right moves into the strip as squares or bars with a fixed
place (a format change: `docs/STRIP.md` and the reader), and its row here says "Carried". A candidate that the client
refuses stays "Not carried" with the error the probe kept.
