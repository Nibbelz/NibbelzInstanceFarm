# Nibbelz Instance Farm

![Nibbelz Instance Farm](media/banner.png)

Gold per hour and an instance tracker for WoW Forever. Stands on its own: no other addon is needed (AH prices optional, see below).

## Features
- **Gold per hour**: a small window for farming sessions. Counts your loot and coins, minus repairs and purchases, and shows vendor, AH and disenchant value, the most valuable item, XP and kills, gold per hour and a history of sessions. A gold goal shows the progress and the time left; the "Zones" tab shows where farming pays best. Optionally (off by default) it asks to start when you enter an instance and saves the session when the instance is reset.
- **Disenchant list** (enchanters): all green and blue weapons and armour of the session in your bags, each with Disenchant and Skip; the materials replace a disenchanted item in the value.
- **Instance tracker**: every dungeon and raid you enter, with time, gold and XP. Counts the limit of 5 instances per hour (account-wide, dungeons and raids) and shows when the next one is free. Coming back into the same instance counts once, also with other dungeons or characters in between: the instance number of the first enemy decides (shown in the tooltip). Resets are detected. Each character remembers whether its gold per hour window and limit bar are open.
- **Limit bar**: a small bar with just "2/5 Instances", a countdown when full and a reset button.
- **Instance window**: the five places of the hour with their countdowns, a reset button that tells the group, gold looted per run. On-screen warning when the limit is full and when an instance is free again; optionally a day limit (30 in 24 hours, off: WoW Forever has none).
- **AH prices** from TradeSkillMaster, Auctionator, Auctioneer or NaowhForever; disenchant value from TSM or Auctionator / NaowhForever.
- Window styles, including the six new ones (Turquoise, Midnight, Frost, Arcane, Graphite, Gold) with round, soft or square corners. Own font (Barlow Condensed, SIL Open Font License), no font of another addon. Each feature can be switched off completely.

## Commands
| Command | What it does |
|---|---|
| `/nif` | Options |
| `/goldhour` or `/gph` | Gold per hour |
| `/instances` or `/inst` | Instance list |
| `/inst bar` | Limit bar on / off |
| `/inst reset` | Reset the instances (outside, as group leader) |
| `/gph goal 100` | Gold goal for the session (`0` = off) |
| `/gph share` | Post the session to the group (`/gph share guild`: guild) |
| `/gph demo` | The disenchant list with sample items (nothing is disenchanted) |
| `/nif minimap` | Minimap button on / off |
| `/nif news` | What's new |
| `/nif style` | Choose the window style |

Minimap button and addon compartment: left-click options, right-click gold per hour, Shift + left-click instances, Shift + right-click the limit bar.
