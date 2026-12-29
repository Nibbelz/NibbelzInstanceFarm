# Nibbelz Instance Farm

## 1.5.3

- **Fixed: the same instance was counted twice.** This client hides the instance number of enemies and spell casts inside instances, so the detection of 1.5.0 never had anything to compare. Now what happened decides: going back into an instance you left less than an hour ago, with no reset in between, goes on with the old entry. The second entry is not made any more, and the chat says "Same instance as before". This also works after dying, logging out, a reload, and with other dungeons or characters in between.
- As a group member the game does not tell you about the leader's reset. There, only going back after dying, after logging in inside, or into a raid counts as the same instance; otherwise it is a new entry.

## 1.5.2

- **Fixed: empty buttons after logging in**: labels such as "Stop & save" and "Reset", or the choice in the dropdown of the gold per hour window, could stay empty after a fresh start of the game, when the addon's own font was not ready yet. All texts are now drawn again after every loading screen and when a window opens.

## 1.5.1

- **Raids count for the instance limit**: a raid you enter now counts for the 5 per hour like a dungeon, in the limit bar, the instance list, the alerts and the minimap tooltip. Raids of the last hour that are already in the list count too. Going back into the same raid (same instance number) still counts once.

## 1.5.0

- **Better "same instance" detection (not reset)**: every instance has its own number, which the addon reads from the first enemy inside. Going back into an instance that was not reset is now found also when:
  - other dungeons came in between (Deadmines, then Ragefire, then the same Deadmines again),
  - another character's entry is in between,
  - the instance was marked as reset (a reset seen in the chat), but its number shows it was not: the number decides, since a real reset gives the instance a new number.

  Right after the last entry it is merged as before; with others in between it stays its own entry but does not count again for the 5 per hour limit (its tooltip says so). Earlier entries of the last 24 hours are compared.
- **Fixed: a wrong instance number** (checked against how Nova Instance Tracker does it). Right after leaving, before the addon noticed, the creatures of the world outside could give the entry their number. Going back in then never matched ("Entered" instead of "Same instance as before"), and after a quick hop out it could even say "was reset" although it was not. Now only numbers of this instance's map count, read while you are inside and never during a loading screen.
- The row tooltip in the instance list shows the instance number, so you can see that two entries are the same instance.
- **Open or closed, per character**: whether the gold per hour window and the instance limit bar are open is now saved for each character on its own. A character keeps it as it was before until you open or close them there.
- **Which reset is which**: the red "Reset" button of the gold per hour window now has a tooltip "Reset gold per hour": it throws the running session away and does not reset the instances. The instance reset buttons (round icon in the title bar and on the limit bar, "Reset" in the instance list) say that they reset the dungeons and leave gold per hour alone.

## 1.4.9

- **A message after every reset**: a click on a reset button (or `/inst reset`) now always gives one line in your chat a moment later: which instances were reset, "All instances have been reset." when there was none to reset, and which could not be reset because players are still inside. In a group, as its leader, the same line goes to the group chat (option "Tell the group about a reset"). The line never says how many instances you have this hour.
- An instance the game could not reset (players still inside) is no longer marked as reset in the list.
- **Reset button on the limit bar and in the gold per hour window**: a small reset icon on the right of the limit bar and in the title bar of the gold per hour window (left of the X) resets all instances, like the button in the instance list. The tooltip shows the limit; the icon is dimmed inside an instance or in a group you do not lead (a click then says why not).
- **"What counts" is a visible dropdown**: the line above the stats of the gold per hour window ("per hour counts coins + vendor value") is now a box with an edge and a down arrow, so it is clear you can click it to choose vendor, AH, disenchant or a mix. On hover the edge lights up in the accent colour. Its list now drops down from the box.
- **Menus stay on the screen**: dropdowns and right-click menus (what counts, post to chat, the options' dropdowns, the instance list) no longer open partly outside the screen. Near the right edge they move left, near the bottom a dropdown opens above its box and a right-click menu above the cursor. They are also as wide as their longest entry.
- Removed code and translations that were never used.

## 1.4.8 (fix)

- **Deleted items come off the gold and gold per hour**: an item deleted soon after looting it (before the bags were checked again) stayed in the session and kept counting. Each looted item now notes how many of it you carry right away, so deleting, using or destroying it takes it out of the session, and its value off the gold and the gold per hour.
- Deleting an item while a merchant, the mailbox, the AH or a trade is open counts as deleted, not as sold or handed over.

## 1.4.7

- **Disenchant list** (for enchanters): a small disenchant icon in the title bar of the gold per hour window opens a list of every green or blue weapon and armour of the running session in your bags (epic items are never listed). Each row has **Disenchant** and **Skip**; a disenchanted or skipped item leaves the list (skipped ones until the next login). Hover a row for the item's tooltip. Not in a fight (the game does not allow it): the list closes when a fight starts and opens again after it. A click only acts while the spell waits for its target, so a failed cast never uses or equips the item. Only for characters with the Enchanting profession. `/gph demo` shows the list with sample items on any character (nothing is disenchanted).
- **Disenchanting: only an item that can be disenchanted is taken out.** In the seconds after a Disenchant cast, the item missing from your bags counts as disenchanted only when it is a green or better weapon or armour. A potion drunk in those seconds no longer counts as the disenchanted item.
- **Instance reset found by the first enemy**: when coming back into an instance shows that it was reset, the new entry now gives the same warnings as entering a new instance: the on-screen "Instance limit reached" warning, and with gold per hour for instances the old session is saved and a new one is offered. The chat line shows the new count right away.
- Removed leftovers of Nibbelz Loot that were never used (roll state icons, search box, icon button, window shadow and its texture).

## 1.4.6 (fix)

- **Item names in the chat lines show correctly**: this client gives item links with the colour as `|cnIQ3:`, which the addon's chat lines ("... is no longer in your bags", "Disenchanted ...") showed as plain text before the name. It is turned into the item's quality colour now.

## 1.4.5 (fix)

- **Fix: logging in on another character no longer empties the running session.** The session is account-wide; since 1.4.2 the bag check took every item that this character does not carry out of it as "gone" (also right at login, when the bags can still read empty). Now the check starts again from the bags of the character at every login and `/reload`.
- The item link for Auctioneer prices is asked the new way (`C_Item.GetItemInfo`), like the item count in 1.4.3.
- **Disenchanting: materials count only for an item of the session.** Disenchanting an item that was in your bags before (not looted in this session) no longer adds its dust, essences or shards to the session. The loot of the seconds after the cast waits until it is clear which item was disenchanted.
- **Disenchant value after the auction house cut**: like the AH value since 1.4.2, the disenchant value (the AH value of the materials) now counts at 95%. Items of a running session get the new value at the next login or `/reload`.

## 1.4.4

- **Stands on its own, no other addon needed**:
  - **Own font**: the styles took the Expressway font from EllesmereUI or ElvUI when one of them was installed. The addon now brings its own font, Barlow Condensed (SIL Open Font License, in `media/fonts`), and falls back to the game font if it cannot be loaded. No font of another addon is used. After updating, restart the game once (a `/reload` does not load new files).
  - **No link to Nibbelz Loot any more**: the one-time takeover of farm sessions, instance list and settings from Nibbelz Loot is gone (it ran on the first start of 1.0.0 and is done), and Nibbelz Loot's minimap tooltip no longer reads this addon.
  - **No link to Nova Instance Tracker any more**: its "[NIT] X has been reset." line in the group chat is no longer read, and the reset line in the chat is posted also when Nova is loaded. Resets by the group leader still reach every member with Nibbelz Instance Farm.
  - AH and disenchant prices still come from TSM, Auctionator, Auctioneer or NaowhForever when one is installed; without them the addon works with vendor values.

## 1.4.3 (fix)

- Fixed the Lua error `Farm.lua:1321: attempt to call a nil value` on every bag change since 1.4.2: the game only has the item count as `C_Item.GetItemCount`. Items that leave your bags are taken out of the session now as described in 1.4.2.
- **Disenchanting takes the item out reliably**: it was often left in the session, because the item was only found through the click on its bag slot (missed with bag addons like Bagnon or Baganator) or the item name the game sends with the cast (often empty). Now the item that is missing from your bags right after the cast is the disenchanted one.
- **Older window styles removed**: EllesmereUI, Naowh, Naowh Midnight and Dark. A saved choice of them switches by itself: Naowh and Naowh Midnight become the new Midnight, EllesmereUI and Dark become Nibbelz style. Left are the six new styles (Turquoise, Midnight, Frost, Arcane, Graphite, Gold), Nibbelz style and Classic.
- **Works without other addons**: the Expressway font was taken from the EllesmereUI folder. Without it, buttons, edit boxes and the dropdown lines showed no text. Now Expressway is used only when an addon has it (EllesmereUI, ElvUI or a SharedMedia font); otherwise every text uses the game font.

## 1.4.2 (fix)

- **AH value after the auction house cut**: the auction house keeps 5% of every sale, so AH prices now count at 95%. This applies to the AH value of every item, to "Best value" and every mix with AH, and to the stats. A running session takes the new values right after the update (`/reload`); saved sessions in the history keep their values. The item tooltip notes the cut.
- **Items that leave your bags are taken out of the session**: a key used on a door, a quest item taken away, a potion drunk, an item destroyed ("[item] is no longer in your bags: taken out of the session."). Not when it goes to a merchant, the mailbox, the AH or a trade: then its value turns into money and stays counted. The bank counts as your bags. Only the looted ones count: with 5 from before and 2 looted, the 2 go out only when fewer than 2 are left. The stats tooltip shows how many went out.
- **Disenchanting: the materials replace the item.** The dust, essences and shards you get count with their AH value, whatever counts; with "Vendor value" they counted nothing before (they have no vendor price), so a disenchanted item just lost its value. Also while the session is paused, when the item was in it. Their tooltip says so.

## 1.4.1 (fix)

### Gold per hour: counting
- **Disenchanting during a session**: the disenchanted item is taken out of the session, and the dust, essences or shards you get from it count instead ("Disenchanted [item]: taken out of the session ..."). Before, the item and its materials both counted. The tooltip of the stats shows how many were disenchanted.
- **The breakdown below Items always adds up**: Vendor, AH and Disenchant are shown whenever they give something. The switches "Show vendor / AH / disenchant value" are gone, because a hidden part made the sum look wrong.
- **Most valuable item** uses the value that counts. With "Vendor value" it showed the AH price, a value that was in no sum.
- **Prices are looked up again** (every 2 minutes while the window is open): an AH or disenchant price that was missing when you looted the item (price addon not loaded yet, no scan) or a vendor price the game had not loaded no longer stays at 0.
- Money from selling to a vendor can no longer count as looted coins.

### Window
- **The gold per hour window can be resized**: drag the corner at the bottom right. The width always; the height while the list ("+") is folded out, the list then gets the room. Double-click the corner for the default size.

## 1.4.0

### Gold per hour: clearer overview
- **The stats add up now**: Coins + Items - Repairs and purchases = **Total** (below a thin line). Before, vendor, AH and disenchant value were three totals next to each other, and which of them counted was not clear.
- **Choose what counts, in every combination**: Best value (all three), Vendor + AH, Vendor + Disenchant, AH + Disenchant, or Vendor, AH or Disenchant only. With more than one, each item counts with the highest of them (an item with a better AH price counts with the AH price, one that is worth more disenchanted with the disenchant value), so the item value is a mix. Click the line at the top of the stats ("per hour counts coins + ...") to switch, or in Options > Gold per hour.
- **Items broken down**: below "Items (23)" you see where their counted value comes from, e.g. "Vendor (12)", "AH (9)", "Disenchant (2)", each with its gold; together they make the item value. Items without a price in what counts are listed as "No price".
- **Hover the stats**: the item value with each of the seven choices side by side (the current one in gold), and how many items have no AH or disenchant price.
- **Items list**: each item shows a second line "V 1.5g · AH 3g · DE -" for its stack; the value that counts is white. The tooltip lists the three values for one item, the counted one in gold, and the stack's value.
- History tooltip: coins, items, costs and the total, the three "all to ..." values below.

## 1.3.1 (fix)

- **The gold per hour window stays open.** It closed by itself when combat started, on a loading screen, when opening the map or when another addon closed windows (it was one of the windows the game closes all at once, like with Esc). Now only the X, `/gph` or the minimap button close it; anything else that hides it is undone right away. It also opens again after a `/reload` or login when it was open before.
- New option "Keep the window open" (Options > Gold per hour, on by default). Switched off, Esc closes the window again like before.

## 1.3.0

### New window styles
- **Six new window styles** in the new Nibbelz design, the same as in Nibbelz Loot: Turquoise, Midnight, Frost, Arcane, Graphite and Gold. Neutral dark panels, white text, the accent colour only on edges, lines and the main button.
  - Rounded windows, buttons and switches, with a soft shadow around windows.
  - Two new choices under Options > General, below Style. They only apply to the six new styles and need a UI reload:
    - **Corners**: Round, Soft or Square.
    - **Title bar**: Line (dark bar with a thin accent line) or Filled (bar in the accent colour with dark text).
  - The main or selected button is filled with the accent colour.
- The style list is sorted: the six new styles first, then "Nibbelz style" (the old "Nibbelz", still the default) and Classic, then the older styles (EllesmereUI, Naowh, Naowh Midnight, Dark) in grey. The old "Midnight" is now called "Naowh Midnight", so it is not mixed up with the new one.
- Window titles and button labels that are too long now shrink or end with "..." instead of running under the buttons.

## 1.2.0

### Gold per hour in instances
- New option (off by default) "Instances: ask to start, save on reset": entering a new instance asks "Start gold per hour for Scholomance?" (not when a session runs already, not after dying or a `/reload`). When the instance is reset (by you, or by the group leader), the session is saved to the history and ended, so each run is its own session.

### Instance tracker
- **Which instance frees up when**: the five places in the instance window show the dungeon and its countdown; every entry that still counts shows "free in 32:10" in the list. The tooltips of the places, the limit bar and the minimap button list the active dungeons with the time they free up.

Checked against Nova Instance Tracker again.
- **Resets by the group leader reach the whole group.** The game shows "X has been reset." only to the leader; now the leader's Nibbelz Instance Farm tells the others' (addon message), and a "[NIT] X has been reset." line from a leader with Nova Instance Tracker counts too. So a member who died, was outside or logged out knows the next run is a new instance ("Scholomance was reset by the group leader (Anna).").
- "Cannot reset X. There are players still inside" counts as a reset too, like in Nova: it is reset for everyone outside.
- The group chat line on a reset now comes for every reset by you as the leader (not only with the button), and not when Nova Instance Tracker is loaded (it posts its own).
- "You have entered too many instances recently": the chat shows what the tracker counts and when the next one is free.
- **Day limit off by default**: WoW Forever has none (Nova Instance Tracker counts none there either). It can still be switched on in the options.
- Lighter: spell casts are only listened to when they can confirm "the same instance" (after dying or hopping out), not in every new instance.

## 1.1.0

### Instance tracker
- **Gold looted per instance works now.** It counts the coins you loot (also your share of the group's) and the value of the items you loot, like gold per hour. Before, it took the change of your money, which repairs, purchases or a `/reload` inside spoiled. Shown in the list (also while you are inside) and in the tooltip with gold per hour for the run.
- **`/reload` inside** no longer starts a new entry: the entry of the instance goes on.
- **Dying no longer counts as a new instance.** Released and ran back as a ghost (up to an hour): it is the same entry ("Back in Scholomance"). Was the instance reset meanwhile, the first enemy inside shows it (its instance number differs) and it becomes a new entry; the leader's "has been reset" line counts too.
- Only enemies can say "a different instance": spell casts may only confirm the same one, so they no longer split an entry by mistake.
- **The five places**: the instance window shows the five places of this hour, each counting down to when it is free again (hover for the times).
- **Warnings on screen**: when an instance fills the limit ("Instance limit reached: 5/5 · next free in 52:10") and when a place is free again, with a sound. Can be switched off.
- **Day limit**: 30 dungeons in 24 hours (like Classic) is counted too and shown from 25 on ("27/30 in 24 hours"), on the bar as well. Can be switched off in the options.
- **Reset button** in the instance window (and `/inst reset`): resets the instances, outside only and in a group only as its leader, and tells the group in the chat ("Instances reset: Scholomance"). The chat line can be switched off.
- The chat line on entering now shows the count with the new instance in it.

### Gold per hour
- **Gold goal**: set one in the options or with `/gph goal 100`. The window shows the progress, a thin bar and the time left at the current pace; a message and a sound when it is reached.
- **Real profit**: repairs and purchases at merchants during the session are taken off (can be switched off).
- **Grey items** count with their vendor value only (can be switched off).
- **Don't count an item**: right-click it in the items list. "Count all items again" in the options.
- **XP and kills**: XP gained, XP per hour and kills (that gave XP) in the window and the history.
- **Zones** tab: the history summed up per zone, best gold per hour first.
- **Post to chat**: right-click the stats (running session) or a session in the history to post it to the group or guild chat; also `/gph share` and `/gph share guild`.

### Options
- The switches sit in two columns, so the window is wider but much less tall; shorter labels.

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
