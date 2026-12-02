# Nibbelz Instance Farm

## 1.0.1 (fix)

- **Instance reset while you were logged out now counts.** Logged out inside, the group resets the instance, you log in again inside the new one: this was taken as the same instance and not counted. Now, like Nova Instance Tracker, logging in inside always counts as a new instance ("Logged in inside Scholomance · 4/5 this hour"). As soon as the instance's number is known and it is the same as before, the two entries are merged again ("Same instance as before: counted once").
- The instance's number is now also read from spell casts (yours and your group's), not only from enemies you target, mouse over or see a nameplate of. So it is known after your first spell or buff inside, usually right away.
- Going back in within 5 minutes (died, hopped out) is only taken as the same instance when its number was known; otherwise it is a new entry that is merged back once the number turns out the same.
- **Gold per hour: the history tab works again.** Saved sessions were kept, but the list broke with a Lua error (`Style.lua:724: attempt to perform arithmetic on a table value`) and showed nothing.
- Pets and companions are no longer used to read the instance's number (they can carry the number of the place they were summoned in).

## 1.0.0 (first release)

First version. Gold per hour moves over from Nibbelz Loot and gets a new partner: the instance tracker with the 5 per hour limit.

### Coming from Nibbelz Loot
- On the first start your farm sessions, the farm history, the instance list, their settings and window positions are taken over from Nibbelz Loot and removed there.
- Window style, window size, AH price source and the surname option are copied (Nibbelz Loot keeps its own).
- Nothing already saved in Nibbelz Instance Farm is overwritten.
- With Nibbelz Loot installed, its minimap tooltip shows the farm session and "Instances 3/5 this hour", and Shift + right-click on its button opens gold per hour.

### Gold per hour (`/gph` or `/goldhour`)
- A small window for farming sessions: start, pause, "Stop & save" and reset. Can start by itself when you loot.
- Counts what you loot yourself (items and coins) and the time it runs; time offline does not count.
- Shows gold per hour, session time and zone, money looted, vendor, AH and disenchant value, the number of items and the most valuable item.
- "+" folds out the items (sorted by value) and the history of finished sessions; right-click a session to delete it.
- Options: what "per hour" counts (best, vendor, AH or disenchant value), which rows the window shows, auto start, delete the history, or switch gold per hour off completely.

### Instance tracker (`/inst` or `/instances`)
- Every dungeon and raid you enter: name, character, date, time inside, gold looted and XP gained (tooltip). Keeps your last 100 instances.
- The limit: 5 dungeons per hour, account-wide; all characters of the account share one count, raids do not count. Shows "3/5 this hour" and, when full, when the next one is free. Entries that still count are marked with *.
- Coming back into the same instance (died, disconnect, quick hop out) counts once: recognised by the instance number in the enemies' GUIDs, or by re-entering within 5 minutes.
- Resets are detected: the game's "X has been reset." line, and also a reset while you were logged out inside (the first enemy's instance number decides).
- A chat line when you enter: "Entered Scholomance · 3/5 this hour" (can be switched off).
- **Limit bar** (`/inst bar`): a small bar with "2/5 Instances" and five segments (yellow at 4, red at 5), counting down when full. Drag to move, click for the list, right-click to hide.
- Right-click an entry to delete it, "Delete all" clears the list. "All characters" only changes which entries the list shows.
- Options: switch the tracker off completely (the saved list stays), the chat line and the limit bar.

### Look and handling
- **First start**: pick the Nibbelz or the Classic style (skipped when the style came over from Nibbelz Loot). Again with `/nif style`; six styles in Options > General.
- **Minimap button**: left-click options, right-click gold per hour, Shift + left-click instances, Shift + right-click the limit bar; the tooltip shows the session and the instance limit. Drag to move, switch off with `/nif minimap`.
- **Addon compartment**: the same clicks and tooltip.
- **What's new**: after an update a small window shows the changes (`/nif news`); can be switched off.
- **Options** (`/nif`, also under Options > AddOns): style, AH price source, window size, gold per hour and instances.
- AH prices from TradeSkillMaster, Auctionator, Auctioneer or NaowhForever; disenchant value from TSM or the Auctionator price API.
- English and German.

### Light on CPU
- The instance counts are kept until the list changes or an entry leaves the hour; the limit bar repaints only when the count or the countdown changes.
- The enemy events are only listened to until the instance's number is known.
- Gold per hour works out the session sums again only when you loot something; each second only the time and the per-hour figure repaint.
- The windows' timers only run while they are open; loot lines are not read when no session runs and auto start is off.

Instance tracking approach inspired by NovaInstanceTracker; own implementation.
