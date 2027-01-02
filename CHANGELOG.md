# RUIN Muster changelog

Versioning: the third number counts the meaningful changes made since the second number last went up.

## 0.9.18

- **Sync from Discord.** Copy the code from RUIN Herald's Sync to App button, paste it in Muster (`/event paste`), and your events, sign-ups and deletions are up to date. What changed is passed on to everyone else in the org, whatever your rank: the code is signed, and every Muster checks the signature. Needs RUIN Core 0.9.16.
- **Copy for Discord is now called Sync to Discord.**

## 0.9.17

- **One button per role in the event list.** Each shows the role's icon, name and count ("Melee 1/12") and fills up with its color as people sign up. Your own role is lit, with a check mark.
- **Titles and counts are always in view.** The buttons sit under the title instead of over it; your raid group and the rally point are on the right.
- **Tooltips show the role counts.** An event's lists every role; a role button's shows who signed up for it.

## 0.9.16

- **Deleted events stay deleted.** An officer who was offline when an event was deleted brought it back for the whole org at their next login. Muster remembers what was deleted, and tells whoever still has it.
- **Withdrawn sign-ups stay withdrawn.** An older copy of an event from another member put you back on the list.
- Attendance counts you by your full name on WoW Forever, and the raid wishlist shows items as links in their quality color.

## 0.9.15

- **World PvP moved to RUIN Warfront.** Most Wanted, bounties (with their claims and witnesses) and enemy-group and under-attack sightings now live in RUIN Warfront, with its new radar, Kill on Sight lists, PvP record and kill announcer. Your Most Wanted history, bounties, claims and sighting settings move over the first time Warfront loads. Muster has four tabs: Events, Plan (Groups and Readiness), Loot and Sightings (world bosses, rares, buffs and anything else).
- Rally points still turn CONTESTED when an enemy sighting comes in nearby; Warfront's sightings (and calls for help) do that now.
- **The War Room is gone.** Squads already planned on an event stay with it, and the reminder still names your squad and leader.
- `/muster bounty`, `claim`, `confirm`, `wanted` and `/muster spot enemy|attack` go to Warfront (and say so when it isn't installed). The key bindings for claiming a bounty, reporting enemies and calling for help moved to Warfront.

## 0.9.14

- Weekly events keep their melee and ranged counts when the next week is posted (they were left out).
- Copy for Discord codes say which weekly series an event belongs to, so RUIN Herald can move a weekly post on to next week.
- **Events deleted from Discord.** An event's creator can delete it in Discord with RUIN Herald's `/event delete`; an officer's RUIN Scribe brings the deletion to the game, and that officer's Muster deletes the event for the org, but only if the creator's character posted it (needs RUIN Scribe 0.1.8).
- **`/event` in game:** `/event link <code>`, `/event discord`, `/event sync` and `/event scribe`, the same words as the Discord commands; `/event` alone lists them. The `/muster` ones still work.

## 0.9.13

- **Fixed: you could lose the Delete button on your own event.** An event you posted before RUIN knew your full name (saved as "Asterion" while you're now "Asterion Sumarr") no longer counted as yours. It does again, by your character or by either spelling of your name. The org admin and the Technical Officer can also delete any event, whatever their guild rank.
- **DPS is now Melee or Ranged.** Each event has Tank, Healer, Melee and Ranged sign-up buttons, and the New event form asks how many of each are needed (the size presets split damage evenly, a little in favor of ranged). Auto-fill, War Room squads, Plan > Readiness and reminders know both. Works alongside older versions: their DPS sign-ups are kept and shown as DPS, events still tell them the total damage needed, and events posted before the split show damage as one number.

## 0.9.12

- **Events made in Discord come into Muster.** When an officer's RUIN Scribe brings events made with RUIN Herald's `/event create`, that officer's Muster adds them at login or reload and shares them with the org. Each is posted by the member's linked character, so it's theirs to edit or delete, whatever their guild rank. Muster remembers the ones it added, so one deleted in game doesn't come back. Discord has them already, so they don't light up Sync to Discord.
- Copy for Discord codes now tell RUIN Herald which Discord-made events the game has, so deleting one in game removes it from Discord too.
- Most Wanted > Recent shows who killed whom in full; the zone and time moved over to make room.

## 0.9.11

- **Events remember who posted them by character ID**, not just by name, so the org's Discord can show every poster's whole name exactly. Only the poster (the game vouches for who sent it) or a verified officer can set it, and editing an event never changes it. Events from older versions simply don't have one.

## 0.9.10

- The Leave and Delete buttons on events are wide enough for their names.
- **Sync to Discord only for changes Discord doesn't have.** Sign-ups and withdrawals that came from Discord no longer light up the Sync to Discord button; changes made in game still do, even on the same event.

## 0.9.9

- **Sign up from Discord.** RUIN Herald's event posts get Tank, Healer, DPS and Withdraw buttons for members with the server's Citizen role. The first time, Herald gives a code: type `/muster link CODE` here once and your Discord account is tied to this character (RUIN checks the game says it's really you). Discord sign-ups reach Muster through an officer's RUIN Scribe at their next login or reload, and are shared with everyone from there. Only verified officers can pass on Discord sign-ups, and your own newer choice in game always wins.

## 0.9.8

- **Times in your clock.** Event times show as 6:00 PM or 18:00, whichever you chose in RUIN Settings > Display > Clock (or like WoW's own clock), including the event picker that was always 24-hour. The New event time box also takes a time typed any way: 18:00, 6pm, 6:30 PM, 1830. (Needs the RUIN Core that has the Clock setting.)

## 0.9.7

- **Sync to Discord** (for officers running the RUIN Scribe). `/muster scribe` turns on a small movable button that appears whenever events, sign-ups or rosters have changed since the game last saved, with how many. One click reloads your UI, which saves them, and the Scribe posts them to the org's Discord within seconds. WoW saves addon data only on a reload, logout or exit, and addons can't reload by themselves, so it always takes the click. `/muster sync` does the same; in combat it waits. Practice events and finished ones don't count.
- **Copy for Discord: no program needed.** A new button beside "Upcoming events" (or `/muster discord`) copies every upcoming event, with sign-ups, rosters and reserves, into a code. In Discord, type `/muster sync`, paste it, and RUIN Herald updates all the event posts; events you deleted disappear there too. Long codes come in a few parts, one per paste box. Anyone can copy; who can paste in Discord is the server's choice (Manage Server by default).

## 0.9.6

- Other RUIN modules can see which roles each upcoming event still needs (Finder lists every event of your activity).

## 0.9.5

- **Raid readiness** (Plan > Readiness). Each member's RUIN shares their Onyxia attunement, fire resistance and potions, elixirs and flasks; the picked raid's sign-ups list theirs, with a summary of roles and who's attuned.
- **A reminder the day before** a raid you signed up for.
- **Wishlist** (Loot > Wishlist). With RUIN Codex: each open raid's bosses, the pieces RUIN members want from them and how high they rank, and who already has each.
- **Most Wanted shows the whole org's kills and deaths.** When you log in, the org brings you up to date on the last week: every member sends their own kills and deaths, and one member passes on the rest. Before, kills were never caught up and you mostly saw your own. A kill passed on for someone outside the org is ignored, and catching up never sets off the revenge or "killed 3 members" alerts.
- **Smoother around enemy players.** The Most Wanted check on each enemy nameplate, and catching up on the org's kills and deaths at login, now take a fraction of the work they did with a month of history.

## 0.9.2

- Version matched to the rest of the RUIN suite; no changes.

## 0.9.1

- Version matched to the rest of the RUIN suite; no changes.

## 0.9.0

- **Sightings at your own spot read "You are here"**: hovering a report made where you stand no longer says "here from you".
- **Rally point always shows on event rows**: on Muster > Events, the rally zone and distance (and CONTESTED) now sit in their own spot beside the role buttons, so a long title or zone name no longer cuts them off.
- **Attendance.** A new Loot > Attendance page shows, for each player this season, the events they attended, the ones they signed up for (and how many of those they kept), the ones they signed up for and missed, and their loot and points from the loot notes. While an event runs, its leaders' Muster notes who's in the group every few minutes and shares it with everyone (only the event's author or an officer can). `/muster attendance` opens it.
- **Reminders.** 30 minutes and 5 minutes before an event you signed up for, Muster tells you, with your role. Turn it off on the Attendance page or with `/muster remind`.

- **Bounty marks are sturdier**: when a nameplate goes away Muster now checks the nameplate system is there first, the same way it does everywhere else, so it can't raise an error.

## 0.8.10

- Version matched to the rest of the RUIN suite; no changes.

## 0.8.9

- Version matched to the rest of the RUIN suite; no changes.

## 0.8.1

- **The bounty mark**: anyone with a bounty on them, or on their guild, wears a crimson seal with a skull over their nameplate and beside their portrait when you target them. Their tooltip says *Bounty* with the reward.
- **Anyone in the org can post a bounty**, on the Bounties page, from a Most Wanted row or with `/muster bounty`. Each member may have five open at once. A bounty stays its poster's: only they or an officer can take it down, and each member shares their own bounties with players who come online.

## 0.8.0 — 2026-11-15

- **Tooltips are compact and sit beside what you point at**: long lines break onto several short ones, and the tooltip opens to the side of the button with more room.
- **Events go on the Guild Calendar too**: posting an event also adds it to the in-game Guild Calendar as a sign-up event (at realm time, weekly if it repeats), when your guild rank may add guild events. A Guild Calendar box on the New event form turns it off.
- Fixed: **Slayers stayed empty on WoW Forever.** Its honorable kill message has no PvP rank, which Muster didn't read; every wording the game uses is read now. And when the game counts a kill without a readable message, the dead enemy player you had targeted gets it.
- **Wanted is the first tab**: Wanted, Events, Plan, Loot, Sightings.
- **No errors from nameplates in fights**: the Most Wanted nearby warning skips what Retail 12 hides about a nameplate in combat.
- **No Guild Calendar entries for rallies** or anything starting within the hour: those are happening now.

## 0.7.0 — 2026-11-12

- **A new look, with the rest of the suite.** Muster's pages take its ember orange through and through: the open tab's underline, check marks, the bar on a row under the mouse and the edge a button gets when you point at it. Its header carries a drawing of rally pennants strung between two poles with lanterns that flicker, and Muster has its own icon (a rally flag) on its tab, its header and in the AddOns list.

## 0.6.0 — 2026-11-11

- Distances to a rally point work on WoW Forever's client (needs RUIN Core 0.6.0).

## 0.5.1 — 2026-11-07

- Item names and details come from C_Item when the old global item functions aren't there (the Retail 12 client WoW Forever runs on), so items stop showing as "Loading item...".
- Wanted notices no longer cause RUIN Core's "blocked from an action" popup in WoW Forever: Core decides when the combat log can be used.
- The event picker (Roster, Raid tools) opens a list of upcoming events instead of stepping through them; Type and Size open lists too (needs RUIN Core 0.5.3).
- Practice mode's check box lights gold on hover, like the rest (needs RUIN Core 0.5.3).
- World sightings: *Find group* opens RUIN Finder, so it wears Finder's color (needs RUIN Core 0.5.3; plain before).

## 0.5.0 — 2026-11-02

RUIN 0.5.0: every addon in the suite moves to 0.5.0 together. Includes Wanted on Retail without the combat log (0.4.4).

## 0.4.4 — 2026-11-01

1 change since 0.4.3:

1. **No "blocked from an action" popup on Retail.** Wanted listened to the combat log for killing blows, and Retail (12.0+) keeps the combat log for Blizzard's own UI, so registering it raised the popup at login. On Retail, Wanted now leaves the combat log alone and counts kills from honor messages and deaths from your own deaths, as before. WoW Forever still uses the combat log.

## 0.4.3 — 2026-10-28

Security update (works best with RUIN Core 0.4.5). Every Muster message is now checked against who sent it. 1 change since 0.4.2:

1. Only an event's author or a moderator (the org admin or a verified officer) can change, delete or roster an event; nobody can post an event in someone else's name. Sign-ups are your own only (your name and GUID). Bounties and their removal come from moderators, loot notes and their points from the event's leader or a moderator, and kills are credited to whoever sent them. A rally pin on everyone's map needs a moderator or a guildmate whose rank may create events. Events more than 90 days out and times in the future are refused, and members pass on only the events others will accept from them.

## 0.4.2 — 2026-10-27

2 changes since 0.4.1:

1. **Five tabs instead of eight:** *Events* (post and sign up), *Plan* (the picked event's *Groups* and *Squads*: the raid roster of groups of five, and the War Room's squads with the after-action report), *Loot* (*Reserves* and *Drops*), *Wanted* (*Most Wanted* and *Bounties*) and *Sightings*. Nothing was removed; `/muster war`, `/muster loot` and `/muster wanted` open the right page.
2. Plan → Squads with no upcoming event says what the page is for instead of showing empty cards.

## 0.4.1 — 2026-10-27

1. **Automatic Most Wanted list.** When an enemy player kills a RUIN member, that member's RUIN tells the org who did it (from the game's death recap, or the enemy player near you who had you targeted). The *Wanted* tab lists the killers of RUIN members this week, most kills first, with their guild, victims and where; officers can post a bounty from a row. A Most Wanted player's nameplate showing up near you raises a warning.
2. **Slayers.** Honorable kills by RUIN members count on the Slayers list, and killing someone on the Most Wanted list is announced.
3. **War Room.** Plan any event as an operation: squads (up to 25 of up to 40) with a leader and an objective, *Auto squads* from the sign-ups (tanks and healers spread first), and an after-action report afterwards. Everyone signed up sees their squad, leader and objective, and the reminder names their squad.
4. **Loot notes.** The event's leaders note who got what (main spec, off spec, bank, disenchant, points and a note); drops your group loots are caught from the loot lines so noting one is a click. Members say which drop they hope for (*I want this*), and everyone sees each player's loot this season.
5. The world boss and buff **timers moved to RUIN Finder** (Finder → Timers); `/muster timer` passes on to it. Events stay pickable for a few hours after they start (loot and reports come afterwards), and an event with an after-action report is kept a week.
6. New commands: `/muster wanted`, `/muster war`, `/muster loot`.

## 0.4.0 — 2026-10-23 · Beta 1

The RUIN Gaming Companion App enters beta: every addon is now 0.4.0. Nothing changed since 0.3.10 apart from the version number. Report what you find under Settings → Feedback.

## 0.3.10 — 2026-10-23

1 change since 0.3.9:

1. Messages and the README point to RUIN's Settings page (renamed from Options in RUIN Core 0.3.18).

## 0.3.9 — 2026-10-23

1 change since 0.3.8:

1. **Event creators follow your guild's setting.** Officers choose which ranks of their guild can create events and rallies (RUIN Core 0.3.17, Options → Org → Guild settings); members of those ranks can post events and manage and arrange their own (officers manage every event). Bounties stay with officers.

## 0.3.8 — 2026-10-21

1 change since 0.3.7 (needs RUIN Core 0.3.15):

1. **An easier New event form.** The start is picked from a day list (today and the next two weeks, shown as *Thu 10/22*), with separate hour and minute boxes and an AM / PM choice, all in your own time. The form is laid out in three rows (title, type and size / start, weekly and rally / description, needs and Post), and Post refuses a start time that has already passed. Event times everywhere in Muster read like *Thu 10/22 8:00 PM*.

## 0.3.7 — 2026-10-19

1 change since 0.3.6 (needs RUIN Core 0.3.12):

1. **Tidier pages, in Muster's color.**
   - Events: the event list comes first. Officers press *New event* to open the form (title and description hints, Type and Size choices, Needs with role icons). Role buttons say what they do on hover, *Leave* shows only for events you signed up for, and *Del* is now *Delete*. Practice mode moved from the sub-tab bar onto the Events page, for members who want to try posting.
   - Sightings: the report card is shorter, and the six alert check boxes moved into an *Alerts* button.
   - Timers: buff rows read *Drops in [ ] min, Announce, Now*, with a hover line explaining each.
   - Bounties: *On a: Guild / Player*, with hints for the name and the reward.

## 0.3.6 — 2026-10-19

1 change since 0.3.5:

1. Back to the original name (Muster) in the RUIN window and addon list, after 0.3.5's short-lived rename. Its tab now sits in the order Guild, Finder, Muster, Pathfinder, Codex, Exchange, Options.

## 0.3.5 — 2026-10-19

1 change since 0.3.4:

1. **New display name** (Events tab, Events & Rallies page), to match the RUIN Gaming Companion App brief and RUIN Core 0.3.10's new tab order. The addon list shows it as "Events (Muster)". The tabs now read in the brief's plain language. Only what players see changed: the addon folder, repository, command and saved-data names stay the same, so nothing needs reinstalling or re-setting.

## 0.3.4 — 2026-10-19

RUIN Intel is retired and folded into Muster (needs RUIN Core 0.3.9). Muster already reacts to something happening in the world or plans a raid, which is what Intel was for.

1. **Sightings page (from Intel):** one button reports an enemy group, an under-attack call, a world boss, a rare, a buff drop or anything else, with your location. Every RUIN member gets an alert, an entry in the 30-minute feed and a pin on the world map and minimap that fades as it ages. Also `/muster spot <kind> [detail]` (and `/intel ...` still works) and two new key bindings (report enemy group, I'm under attack).
2. **Timers page (from Intel):** world boss kills and world buff drops, with "Now" and "drops in N minutes", shared with the org and re-sent to anyone who logs in.
3. **Find group:** boss, rare, enemy and under-attack sightings have a *Find group* button that lists you in RUIN Finder for that activity (needs Finder 0.3.2).
4. Rally points react to sightings directly, no separate addon needed. Your RUIN Intel reports and timers are copied across once. Old Intel versions still in the org are still understood.

## 0.3.3 — 2026-10-18

3 changes since 0.3.0 (needs RUIN Core 0.3.7). RUIN Warfront is retired: RUIN's world PvP runs on Overlord Forever, and the Warfront features Overlord has no match for move here.

1. Rally points: tick *Rally here* when posting an event, or type `/muster rally <name>` to call a rally right where you stand. The meeting place is pinned on everyone's world map and minimap from 3 hours before the start to 2 hours after, with its distance in the event list. When RUIN Intel reports enemies within about 300 yards, the rally is marked CONTESTED for 10 minutes and everyone is alerted.
2. Bounties (from Warfront): officers post a bounty on a rival guild or player with an optional reward (Bounties page, or `/muster bounty guild|player <name> (reward)`). Kill one, target the body and claim (`/muster claim`, or the new key binding); another RUIN member nearby confirms (`/muster confirm`). Practice mode covers bounties too.
3. New RUIN look (the Muster tab, part of the RUIN Gaming Companion App), Retail's interface number in the TOC, and a pointer to Overlord Forever for the faction-wide campaign, keeps, captures and Most Wanted.

## 0.3.0 — 2026-10-18

- Suite release: every RUIN addon moves to 0.3.0 together, bringing everything from the 0.2.x entries below. No further code changes.
- Needs RUIN Core 0.3.0.
- From now on a RUIN addon's 0.3.x number counts its own changes since this release.

## 0.2.6 — 2026-10-18

6 changes since 0.2.0:

Needs RUIN Core 0.2.6 or later.

1. Events have a description, a size, and how many tanks, healers and DPS are needed. The list shows have/need per role, and hovering shows details and who's coming.
2. Weekly events: tick Weekly and next week's event is posted once this week's starts.
3. Raid roster: officers auto-fill groups of five and a bench, move people by clicking, and send the roster. Members get an alert with their group, and reminders include it.
4. Soft reserves: one reserved item per player per event, with clashes counted.
5. Other modules can read open slots and upcoming events, so RUIN Finder lists events that need players and RUIN Codex plans raids into Muster.
6. The page is split into Events, Roster and Reserves, with role icons on the sign-up buttons.

## 0.2.0 — 2026-10-18

- Suite milestone: every RUIN addon moves to 0.2.0 together. No code changes since the last 0.1 release.
- With RUIN Core 0.2.0, this module's page opens in the new RUIN window with its own themed header: flickering torches and pennants.

## 0.1.2 — 2026-10-18

- Fixed: "Binding header RUIN was attempted to be loaded more than once". Each module now has its own section under Key Bindings, and all of its bindings load.
- Practice mode: while not connected to RUIN, anyone can post events to try the page. Practice events stay on your own screen.
- Practice mode switch: a "Practice mode" checkbox on the Muster page and /muster practice. Practice events and their sign-ups stay on your own screen, and switching practice off clears them.

## 0.1.0 — 2026-10-18

First proof of concept.
