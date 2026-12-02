# Nibbelz Instance Farm

## 1.0.0

First version. Gold per hour comes over from Nibbelz Loot, together with the new instance tracker.

- **Taking over from Nibbelz Loot**: on the first start, your farm sessions, the farm history, the instance list and their settings (and window positions) are taken over from Nibbelz Loot and removed there. The window style, size, AH price source and the surname option are copied. Nothing already saved in Nibbelz Instance Farm is overwritten.
- **Gold per hour** (`/goldhour` or `/gph`): a small window for farming sessions. Counts your loot and coins and shows vendor, AH and disenchant value, the most valuable item, gold per hour and a history of sessions (right-click to delete one). Start, pause, stop and reset; can start by itself when you loot. Can be switched off completely in the options.
- **Instance tracker** (`/instances` or `/inst`):
  - Every dungeon and raid you enter is listed: name, character, date, time inside, gold looted, XP gained (tooltip). Right-click an entry to delete it, "Delete all" in the title bar clears the list.
  - Counts the instance limit: 5 dungeons per hour, account-wide (raids do not count). All characters of the account share one list and one count (saved per WoW account); "All characters" only changes which entries the list shows. Shows "3/5 this hour" and, when full, when the next one is free. Entries that still count this hour are marked with *.
  - Coming back into the same instance (after dying, a disconnect, a quick hop out) counts once: recognised by the instance number in the enemies' GUIDs, or by re-entering within 5 minutes. A reset ("X has been reset.") makes the next entry a new instance.
  - A chat line when you enter ("Entered Scholomance · 3/5 this hour"), can be switched off in the options.
  - Addon compartment tooltip and, with Nibbelz Loot, its minimap tooltip: "Instances 3/5 this hour" (switch "Instances this hour" in Nibbelz Loot > Options > General).
  - Instance limit bar: a small window with just "2/5 Instances" and five segments that fill up (yellow at 4, red at 5); when full it counts down "next free in 12:34". Switch it on in the options ("Show the instance limit bar") or with `/inst bar`. Drag to move, click to open the instance list, right-click to hide.
  - Logged out inside and the instance was reset meanwhile (so the reset line never reached you): going back in within 5 minutes is checked. The first enemy's instance number decides; a different number makes it a new instance ("X was reset: a new instance") and it counts.
  - Options category "Instances": "Instance tracker on" switches the whole feature off (no tracking, no events, no bar, no window, no tooltip line; the saved list stays), plus the chat line and the limit bar.
  - The list keeps your last 100 instances (saved, no time limit); only when there are more, the oldest one goes.
  - Light on CPU: the counts are kept until the list changes or an entry leaves the hour; the bar repaints only when the count or the countdown changes; the open window updates only the countdown and the visible rows each second; the enemy events are only listened to until the instance's number is known.
  - Approach inspired by NovaInstanceTracker; own implementation.
- **Light on CPU (gold per hour)**: the sums of a session are worked out again only when you loot something; while the window is open only the time and the per-hour figure repaint each second; the timers of both windows only run while they are open; loot lines are not read when no session runs and auto start is off.
- **Options** (`/nif`, addon compartment, Options > AddOns): style, AH prices, window size, gold per hour and instances.
- **Addon compartment**: left-click options, right-click gold per hour, Shift + left-click instances, Shift + right-click the limit bar.
- **First start**: a window lets you pick the Nibbelz or the Classic style (not when the style was taken over from Nibbelz Loot). Again with `/nif style`.
- **What's new**: after an update a small window shows the changes (`/nif news`). Switch it off in the window or in Options > General.
- **Minimap button** (bag icon, same look as Nibbelz Loot's): the same clicks and tooltip as the addon compartment; drag it around the minimap. Switch it off in Options > General or with `/nif minimap`.
- With **Nibbelz Loot** installed, its minimap button shows the farm session and the instance limit in the tooltip, and Shift + right-click opens gold per hour.
