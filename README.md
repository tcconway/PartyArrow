# PartyArrow
PartyArrow adds compact directional arrows that point to your party members, making it easy to stay together in the open world. Each arrow shows distance in the game's own units, so it matches spell ranges, and updates in real time as your group moves.

Supports Retail (Midnight, 12.x), Classic Era (1.15.x), TBC Anniversary (2.5.x) and WoW Forever (1.60.x), in English and French.

## Features

* Appears automatically when you join a party; hidden when solo or in a raid
* Directional arrow and distance for each party member, accurate across zone borders
* Shows a member's zone when they're elsewhere, and Offline status
* Dead members get a ghost arrow with a skull pointing to their body, even after they release
* Per-class arrow textures
* Draggable arrow box with saved position
* Settings page (`/pa`) to show/hide and lock the arrows, preview them with the demo, switch distances to real meters, sort members by join order, class or name, choose an arrow style (Default or Modern), change the box size, stack the arrows vertically, set the background transparency, and fade the box until you mouse over it

## Commands

* `/pa` (or `/partyarrow`): open the options panel
* `/pa show` / `/pa hide`: turn the arrows on or off for when you're in a party
* `/pa lock` / `/pa unlock`: lock or unlock the arrow box
* `/pa reset`: reset the arrow box position
* `/pa debug`: print map and group info for bug reports
* `/pa demo`: show four pretend party members (one dead, one offline, one on another continent) to try PartyArrow solo; run it again or `/reload` to stop

## Reminder

* WoW doesn't share player positions with addons inside instances (dungeons, raids, delves, scenarios and so on), so PartyArrow doesn't work there until Blizzard changes this. The arrows come back when you leave.
* If a party member is on another continent, their slot shows only the zone they're in, not an arrow.

## Notes

* Party only, not raids
* A globe with a question mark means PartyArrow doesn't know where that member (or a dead member's body) is
* Bugs and ideas: [GitHub issues](https://github.com/tcconway/PartyArrow/issues)
