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
| Health in hit points, missing | `UnitHealth`, `UnitHealthMissing` | SecretReturns | `UnitHealth` secret in every sample (P2). Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): `UnitHealth` and `UnitHealthMissing` secret for every unit, in and out of combat; drawn as bars, no draw failure counted; in one frame in combat the bars agree with the game's frames (the pet's missing health about 1,040 of 2,000 against 1,042 on its frame; the target's about 1,940 against 1,942) | **A cell** since HelloLink 0.23.1.28, off by default, not seen live (`docs/specs/802.md`): the target's and the pet's missing health | A bar's length, against a fixed full bar | `health`; `health missing` |
| Maximum health (not player, pet) | `UnitHealthMax` | SecretWhenUnitHealthMaxRestricted | Secret (P2). Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): in combat the target's maximum secret in every read; out of combat plain in 94 of 2,729 reads; the player's and the pet's plain. A bar against the secret maximum drew; in one frame the target's health 57 per cent against 57 on its frame | **A cell** since HelloLink 0.23.1.28, off by default, not seen live (`docs/specs/802.md`): the target's, against a fixed 10,000 | A bar's maximum | `health` (its maximum) |
| Heals coming, absorbs | `UnitGetIncomingHeals`, `UnitGetTotalAbsorbs`, `UnitGetTotalHealAbsorbs` | SecretReturns | Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): `UnitGetIncomingHeals` secret for the player and the pet; for the target nil in all 1,690 reads in combat, for the target's target nil in 11 of 1,439; `UnitGetTotalAbsorbs` secret for every unit. The counts give the kinds and that the draws were not refused; the one frame checked shows no heal or absorb fill, so the lengths are not checked. `UnitGetTotalHealAbsorbs`: not measured | Not carried | A bar's length | `heals coming`; `absorbs` |
| A party member in range | `UnitInRange` (in range, and whether the range was checked) | SecretReturns | Not measured (a target's range was secret, 0.8.3). Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): `UnitInRange` and its checked flag both secret for every unit (no party member); drawn as squares, no draw failure counted; the colours not checked | Not carried | A square from each boolean | `range, vertex colour`; `range, colour`; `range checked` |
| A spell in range | `C_Spell.IsSpellInRange` | none | Read in combat on a hostile target: true, false or nil by spell (`plan/05` section 31, 30 Nov 2026); not measured on a party member | Party section's heal range bit, with a known bit | Plain read | – (`plan/01` section 26) |
| Distance | `UnitDistanceSquared` (yards squared, and whether it was checked) | none | Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): a plain number for every unit. Checked in 2,146 of 6,585 reads in combat (the player always, the target's target in 418 of 1,439) and 5,703 of 14,316 out of combat (all the player's); never the pet or the target. An unchecked number means nothing | Not carried | Plain read if not secret; else a bar, with the checked flag as a square | `distance`; `distance checked` |
| Interaction distances | `CheckInteractDistance` | none | Read in combat on a hostile plate (`plan/05` section 31, 30 Nov 2026); not measured on a party member. Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): `CheckInteractDistance(unit, 4)` plain in combat: true in 1,316 of 1,690 reads of the target. The client's answer only: no distance was measured apart | Party section's 28 and 10 yard bits (party1 to party4); **Carried** since HelloLink 0.23.1.17 for the target: the fight section (`docs/STRIP.md`, id 15), bit 2 | Plain read | `interact 28 yd` (read only); section 26 |
| Threat state | `UnitThreatSituation` | SecretWhenUnitThreatStateRestricted | The mouseover's secret in combat (0.8.2). Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): `UnitThreatSituation` in combat, for the player and the pet: a plain number, or nil (the player 260 of 1,728, the pet 535); against the target likewise. Through the `targettarget` token: plain alone; against the target secret in 1,356 reads and nil in 83. Nil in every read out of combat. Party units: not measured | Party section's aggro bit, with a known bit; **Carried** since HelloLink 0.23.1.13: the threat section (`docs/STRIP.md`, id 14), `UnitThreatSituation(unit)`; against the target (`UnitThreatSituation(unit, "target")`) for the player and the pet **Carried** since HelloLink 0.23.1.17: the fight section (`docs/STRIP.md`, id 15) | A bar of 0 to 3 | `threat`; `threat on target` |
| Threat values | `UnitDetailedThreatSituation`, `UnitThreatPercentageOfLead` | SecretWhenUnitThreatValuesRestricted | `UnitDetailedThreatSituation` for the player and the pet: readable once the unit is on the mob's list (`plan/05`, P2 again). `UnitThreatPercentageOfLead`: not measured. Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): the third value (scaled per cent), in combat: plain or nil for the player and the pet; through the `targettarget` token secret (1,356) or nil (83). `UnitThreatPercentageOfLead`: not measured | The player's and the pet's threat per cent on the target, 0 to 100 (`docs/STRIP.md`, the `threat` block, id 14); **Carried** since HelloLink 0.23.1.13: the threat section (`docs/STRIP.md`, id 14) | Plain read | `threat per cent` |
| Dead or ghost, connected | `UnitIsDeadOrGhost`, `UnitIsConnected` | none | Dead read (P2). Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): both plain in combat | Party section's bits 1 and 2 (the player, party1 to party4); the player dead also the state flag 64; the pet dead **Carried** since HelloLink 0.23.1.17: the fight section (`docs/STRIP.md`, id 15), bit 1 | Plain read | `dead`; `connected` (read only); section 26 |
| Aura data (name, dispel type, time) | `C_UnitAuras.GetAuraDataByIndex` and the like | SecretWhenUnitAuraRestricted | In combat the call fails: "Auras cannot be accessed when secret while tainted" (0.8.3). Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): in combat `GetUnitAuraInstanceIDs` failed in every read, for every unit ("Auras cannot be accessed when secret while tainted"); out of combat a debuff's colour drew 1,663 times (the player 647, the pet 753, the target 212, the target's target 51). The dispel filter (`HARMFUL\|RAID`) gave no id in all 14,316 reads out of combat | Party section's aura byte, out of combat only (known bit 128) | The dispel type: a colour from `GetAuraDispelTypeColor`; a buff's presence: open | `dispel colour` (a debuff the player can dispel); `debuff colour` (any debuff) |
| Aura instance ids | `C_UnitAuras.GetUnitAuraInstanceIDs` | none (needs aura access) | Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): out of combat a plain number for the first debuff (1,663 reads) or none; in combat the call failed in every read, as above | Not used | Plain read, feeds the dispel colour | `dispel colour`, `debuff colour` (their reads) |
| A unit's cast | `UnitCastingInfo`, `UnitChannelInfo` | SecretWhenUnitSpellCastRestricted | The player's cast read (P2). Another unit's: not measured. By the mark's own text (`SecretPredicatesDocumentation.lua`, 28a0b34) it is secret whenever the unit is not the player or their pet, in or out of combat, but for a spell flagged never secret; `castBarID` is NeverSecret, in the `UNIT_SPELLCAST_*` events too | The state flag "casting" (the player) | Plain read for the player | – (`cast` and `channel` give its time) |
| A unit's cast, as time | `UnitCastingDuration`, `UnitChannelDuration` | SecretReturns (`UnitCastingDuration` only; `UnitChannelDuration` has no SecretReturns mark) | Paint probe, 10 Dec 2026 (a hunter and its pet, solo; `plan/01` section 28): both give an object (`userdata`) while a cast or channel runs, nil otherwise; `SetTimerDuration` took it with no draw failure counted, in combat too; the bar's run not checked | **A cell** since HelloLink 0.23.1.28, off by default, not seen live (`docs/specs/802.md`): the target's and nameplate1 to nameplate4's | A timer bar (may be refused) | `cast`; `channel` (`UnitChannelDuration`) |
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
stays clear for nil and for secret; why a read is nil was not checked. Party units stay open until a run with a party member.
**Carried** (RA2): the mob's target, the threat state and the per cent since HelloLink 0.23.1.13 (the threat section,
id 14); the player dead in the state flags and the party section; the pet dead, the target's
`CheckInteractDistance("target", 4)` and the player's and the pet's threat state against the target since HelloLink 0.23.1.17 (the fight
section, `docs/STRIP.md`, id 15). Each has a known bit or a not-known code (255) for a secret, failing or missing read;
nil has its own code (254) for a state, and leaves a known bit clear. Not carried: the party units' state against the target (no live read of a party member yet; the threat section gives their full state on any mob, 0 to 3, and the party section's aggro bit only whether it is 2 or 3). Health missing drew and agrees with the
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

## 4. Ways found in the client's source (12 Dec 2026)

The owner asked for every way a reader could get these values, written down before any is built: buffs and debuffs,
casts (other units' too), every health number, the creatures near the character, their actions, and objects to
interact with (a herb). Nothing here is built or measured yet: each line is what the source says, and each way needs
a probe before the strip carries it. What a person sees does not matter: only what the reader can measure.

Source: the forever-branch UI source mirror `Ketho/wow-ui-source-forever`, commit e52e9b1 (5 Dec 2026), the same as
section 1: `Interface/AddOns/Blizzard_APIDocumentationGenerated` (the marks) and `Interface/AddOns/Blizzard_AuraContainer`
(the aura container's code). Other add-ons' own claims (CurseForge pages for Forever, game version 1.60.1) are named
as claims only.

### 4.1 Buffs and debuffs: the client's aura container

- `AuraContainer` and `AuraButton` are intrinsic frame types (`Blizzard_AuraContainer.xml`, `Blizzard_AuraButton.xml`).
  The client's own code fills them from `C_UnitAuras`; an add-on makes one, gives it a unit and filters, and the client
  draws the auras. Add-ons for Forever say the container keeps updating in combat (Forever Unit Frames, X-Perl
  UnitFrames Forever). Measured here: an add-on's own `GetUnitAuraInstanceIDs` fails in combat (section 2). Whether
  a container that HelloLink makes runs untainted in combat: not measured.
- A custom aura button (`Blizzard_CustomAuraButton.lua`) takes the add-on's own regions:
  `SetDurationBar(statusBar, options)` (the time left, as a bar), `SetApplicationBar(statusBar, options)` (the stack
  count, as a bar), `AddDispelTypeTexture(texture, options)` (a colour by dispel type), `SetDurationCooldown`,
  `SetIcon`, and text regions (`SetDurationText`, `SetApplicationCount`, `SetDispelTypeText`). The bars and the colour
  are what the reader can measure; a button shown or hidden says whether the aura is there.
- Which aura goes to which button: an aura group's `candidateFilters` (`AuraContainerUtil.DoesAuraPassCandidateFilters`).
  - `includeSpellIDs` and `excludeSpellIDs` (one spell, so one place on the screen, says which aura it is) are applied
    only where `AuraContainerUtil.CanApplyIdentityCandidateFilters` allows: a spell flagged never secret
    (`C_Secrets.GetSpellAuraSecrecy`), a buff on the player, a group member or their pets, a buff on a friendly unit,
    a debuff on a hostile unit. Not allowed: a debuff on a friendly unit (the player's own and the party's) and a buff
    on a hostile unit; there a filter with `includeSpellIDs` rejects every aura.
  - Allowed on any unit: `includeDispelTypes` and `excludeDispelTypes` (Magic, Curse, Disease, Poison), `isBossAura`,
    `isBossOrRoleAura`, `isRoleAura`, `isPriorityAura`, `isFromPlayerOrPlayerPet`, `isStealable`, `canApplyAura`,
    `processedAuraType`, `maxDuration`.
- So a reader could get, without the add-on knowing: one place per wanted spell (a buff on the group, a debuff on the
  target), each with its time left and stacks as bars; and for the group's debuffs, one place per dispel type, with
  the time left. Probe first: a container made by HelloLink, in combat, on the target and on the player.
  `/hlink probe aura` (HelloLink 0.23.1.15, `plan/01` section 31).
  Measured on 13 Dec 2026: made out of combat, the slots and bars work; in combat the client fills the target's slot
  with the player's debuff and moves its duration bar, while the add-on's reads of the button are refused. Made in
  combat, each setup step on the button failed at its first call, so the container must be set up out of combat.

### 4.2 Health numbers

- `UnitHealth`: SecretReturns. `UnitHealthMax`: SecretWhenUnitHealthMaxRestricted. `UnitHealthPercent`: SecretReturns,
  SecretWhenCurveSecret.
- A bar: `StatusBar:SetMinMaxValues` and `SetValue` accept a secret argument from an add-on (AllowedWhenTainted). The
  paint probe drew the missing health against a fixed full bar and it agreed with the game's frames in one frame
  (section 2). A bar's resolution is its length in pixels.
- Text: `AbbreviateNumbers` accepts a secret argument (AllowedWhenTainted; its string return has no SecretReturns
  mark, so whether that string is secret is not known: probe), and
  `FontString:SetText` and `SetFormattedText` accept one (AllowedWhenTainted; the text becomes secret). `SetFont` takes
  a plain font path. So an add-on can write the number in a font of its own whose digits are block patterns, at a
  fixed place, and the reader reads the blocks as it reads squares. Not tried: whether the client draws such glyphs
  sharp enough at 1 pixel, and whether a secret text blocks anything else (SecretArgumentsAddAspect).

### 4.3 Casts, other units' too

- `UnitCastingInfo`: SecretWhenUnitSpellCastRestricted. `UnitCastingDuration`: SecretReturns, MayReturnNothing.
  `UnitChannelDuration`: MayReturnNothing.
- `StatusBar:SetTimerDuration` is marked AllowedWhenUntainted, but the paint probe gave it the duration object in combat
  with no draw failure counted (section 2; the bar's run not checked). A timer bar is measurable.
  Built since HelloLink 0.23.1.28, off by default: `docs/specs/802.md`, with what tells a finished cast from an interrupted one and
  where the spell itself can come from (the client's combat log file). The live check: `plan/01` section 45.
- The creatures near the character: each hostile nameplate has a unit token (`nameplate1` and on), which these calls
  take. So a bar per plate for its cast and its health. Add-ons for Forever show cast bars on nameplates (Kix Plates,
  Shadowed Unit Frames Redux: claims).

### 4.4 Positions, facing, objects

- `UnitPosition`: only its secret arguments are restricted. Measured here: the player's z was 0 (`plan/05`, 15 Nov
  2026). Other units: not measured.
- `UnitPositionFrame` (`FrameAPIUnitPositionFrameDocumentation.lua`): `AddUnit(unit, asset, width, height, r, g, b, a,
  sublayer, showFacing)` lets the client draw a unit's pin, with its facing, on a map frame. Which units the client
  draws (the group only, or a target, or a nameplate): measured on 13 Dec 2026 (`plan/01` section 30): it takes a target
  and nameplates with no error; one capture out of combat showed only the player's pin (why not known; in combat not
  measured).
- A nameplate's screen position is refused in combat (`GetCenter`: "Can't measure restricted regions", `plan/05`).
- The nearest object or creature of a kind (`UnitDocumentation.lua`): `ClosestGameObjectPosition(gameObjectID)` and
  `ClosestUnitPosition(creatureID)` each return `xPos`, `yPos` and `distance` of the nearest one with that id. Both are
  SecretReturns and MayReturnNothing; their arguments are AllowedWhenUntainted. So an add-on gets secret numbers (or
  nothing) for a herb's or a creature's id, and could draw them as bars (section 4.2). Not known: the units of `xPos`
  and `yPos`, the range, whether an add-on's call returns anything, whether it works in combat. Probe: one herb id and
  one creature id near the character: `/hlink probe where` (HelloLink 0.23.1.14, `plan/01` section 30).
  Measured on 13 Dec 2026: `ClosestUnitPosition` gave nothing to the add-on in 1869 calls (the target's id, 1783
  in the capture; out of and in combat); the object call is not tried yet.
- The minimap draws tracked herbs and minerals (`C_Minimap.SetTracking`, `GetViewRadius`). A reader could find their
  marks on the minimap's pixels, as a bearing and a distance from the player: a reading of the client's own picture,
  not a strip value.
  A way with no pixels, to probe first (#794): `Minimap:UpdateMouseoverAtPoint(pointX, pointY)` (`MinimapFrameAPIDocumentation.lua`,
  SecretArguments AllowedWhenUntainted, no return) and `C_TooltipInfo.GetMinimapMouseover()` (MayReturnNothing, no secret mark).
  The client's own UI calls the tooltip while the mouse is over the minimap and never calls the first. Not known: the point's
  unit, whether an add-on's call is answered, and in combat. Probe: `/hlink probe minimap` (HelloLink 0.23.1.26, `plan/01` section 43).
- The soft interact target (one object) is on the strip already (the soft section).
