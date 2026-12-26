# Changelog

## 0.38.17 (not released yet)

- **Fishing tooltip**: the catches for each skill range no longer print on top of each other
  (the same fix covers other tooltips with several rows under one label). It's titled
  "Fishing", and the skill-up line gives the odds at both ends of the step ("about 1 in 7
  catches at 225, 1 in 10 by 300").
- **Disenchant tooltip: "check the AH first" when a market value beats the vendor**: with no
  fresh AH listing, a market value that would beat the best choice (by the same margin a
  listing must) now gives "Best: check the AH first, market ~4g 75s (none listed fresh)"
  instead of "sell it to a vendor" (a 64s dagger worth ~4g 75s). A lower market value is
  shown on the AH line ("none listed fresh, market ~20s"). The advice elsewhere (the
  crafted-items list, the report) still counts only fresh prices.

## 0.38.16

- **`/sr log` trainer entries list the trainer's recipes again**: on Forever the list is
  still empty when the trainer window opens, so the log now fills that visit's entry when
  the list arrives (TRAINER_UPDATE) instead of saving it empty.
- **Fewer re-plans while you stand still**: bag, currency and reputation events that change
  nothing a route reads (no reagent, pattern, tool or smelting count, no Favor, no standing
  with a recipe faction) no longer re-plan the route. New `/sr replans` lists the last 20
  re-plans with what caused each and how long it took.
- **New Professions window** ("Professions" on the route window, or `/sr overview`): a card
  for each crafting profession you have, with your skill, what its route to 300 costs and how
  many of its recipes you know. Click a card (or Route) for its route, or Recipes for its
  recipe collection.
- **Recipe collection** (Recipes on a card, or `/sr recipes`): every recipe of a profession,
  known ones in white, with the skill it is learned at, how you get it (trainer and fee, quest,
  pattern from a vendor, and which faction's, or where it drops) and what one craft costs at today's prices. Hover a
  recipe for its materials; click one for a waypoint to its trainer, quest giver or pattern
  vendor (a recipe with no place, like a drop, clears the arrow an earlier click there set).
  "Not known only" hides what you have; < and > switch profession.

- **Buy route mats at a vendor:** when a vendor sells materials your routes still need (thread,
  dyes, vials, flux...), a "Buy route mats" button above the vendor window buys them in one
  click. The amount is what the next steps of your routes need (the same as the bank button takes,
  with your safety margin), minus what you have in your bags and bank. Limited stock is respected, items sold in bundles are bought in whole
  bundles, and the total is on the button before you click; hover it for the list. Anything the
  AH sells cheaper is left to the shopping list. Short of money, it buys what it can and says so.
  The chat line after buying waits until the items are counted in your bags (it could say
  "nothing could be bought" after a good purchase), and a second click while they arrive buys
  nothing.

- **Route costs use what the amount really costs on the AH:** after a scan, the materials your
  routes buy were priced along the AH's price ladder for the amount you need, but the recipes they
  were compared with only had their cheapest single listing. A recipe needing many of a thinly
  listed item could win that way. Now the routes are planned again with the new prices, and
  materials they then pick are priced along their ladder too (at most two extra rounds, so the
  scan stays short). The ladder is kept, so a changed amount is priced again without a search.

- **Selling counts the AH's deposit and the house you sell at:** with "Expect to sell what you
  make" on, the money back is now the share you expect to sell after the AH's cut, minus the
  deposit you lose on the share that doesn't sell. Two new options under it: "Sell at a neutral
  auction house" (15% cut, 5 times the deposit) and "Listing time" (2, 8 or 24 hours; the
  deposit grows with it). Default: your faction's AH, 24 hours. Checked on Forever: the faction
  AH's 5% cut, its deposit (5% of the vendor price per 2 hours) and the 2/8/24 h choices. The
  neutral AH's (classic) rules are not checked yet.

- **The route window can be resized:** drag the grip in its bottom-right corner to make it
  bigger, so more steps fit without scrolling. The steps, the skill bar and the footer follow the
  new size (the footer's "planned in" time, cut while the window was narrow, comes back when you
  widen it). It never gets smaller than before (600 x 590) or bigger than your screen. The size is
  saved with the window's position; `/sr window reset` puts it back to its first size, in the
  middle of the screen.

- **SkillRoute's buttons no longer draw over windows in front:** the "Scan AH" button on the
  auction house and the "Route" button on the profession window were on a higher layer than every
  window, so another window opened over the AH or profession window still showed them. They now
  sit on their window's own layer, a few levels above it, so a window in front covers them. The
  "Take route mats" bank button is on the same layer as the game's windows and comes to the front
  when it shows or when you click it.

- **Your Buy-tab search for one gear version is saved again:** since the "gear versions" fix
  below, a search on the Buy tab for one version (for example "of the Sorcerer") saved nothing,
  so the tooltip kept an older price. The auction house's own version number on each listing
  now decides; the item link is only read when that number is missing. Your own listings are
  still left out.

- **The buy panel stays on screen:** it always docked to the right of the auction house, so with
  the AH window on the right side of the screen half the panel was off-screen. Each time it opens it
  now docks on the right if it fits there, else on the left, else it is kept on screen. Dragging
  the auction house while the panel is open docks it again when you let go.

- **Clicking the mini panel brings the profession window to the front:** with another addon's
  window over the profession window, a click on the docked mini panel left both behind it (only a
  click on the profession window itself worked). Now the profession window and the mini come to
  the front together. In combat a protected profession window is left where it is.

- No change in game. A daily `TOC interface update` workflow checks Blizzard's version server and
  opens a pull request when the TOC `## Interface` line is behind. It never pushes to main and
  never releases.

- No change in game. The GitHub workflows now pin their actions to exact commits, keep
  write access and the checkout's git credentials only in the release job that pushes the tag,
  and a new `workflow lint` check (zizmor and actionlint) runs whenever a workflow file changes.

- **Disenchant log works on Forever:** with `/sr log` on, a disenchant raised a Lua error and
  the log stopped advancing, because Forever has no `GetItemInfo` (only `C_Item.GetItemInfo`).
  Item names in the shopping list and the AH price log now come from `C_Item.GetItemInfo`
  too, instead of the stored name or "item N".

- **Recipes learned at 125-149 point to the nearest trainer who teaches them:** Iron
  Buckle and Golden Rod sent Horde blacksmiths in Undercity to Orgrimmar, though the
  Undercity trainer teaches them. A trainer who trains up to 150 also teaches the recipes
  learned under 150 (and likewise under 75 and 225), so those trainers now count too. And
  when you open a trainer's window, SkillRoute notes which recipes that trainer lists and
  counts them from then on, whatever the data file says.
- **A step that reaches its end isn't stretched:** at the end of a Heavy Blasting Powder
  step shown "to 138", the route could make it 138-142 and push the next step back after a
  small price move. The step shown next now keeps its recipe and range too, like the step
  you're on, unless another gets 10% cheaper per point.
- **Saru Steelfury's spot in Orgrimmar is right:** the arrow pointed about 135 yards away
  while you stood next to him. He's now at 82.3, 23.2, where the game shows him.
- **Trainers you've visited count for the Orgrimmar and other AllTheThings trainers too:**
  the trainer-window memory above was ignored for trainers the data lists from
  AllTheThings (Saru Steelfury, Snarl and others).
- **/sr log notes both map coordinates:** entries only had the x coordinate.
- **A skill-up no longer changes the step you're on:** after one craft of the step shown,
  the route could switch to another recipe, for example to Cured Heavy Hide that only later
  gloves need, at a low skill-up chance, plus a pattern to buy. The step you're on now keeps
  its recipe to where it was shown ending unless another is clearly cheaper in what you'd
  pay now, and materials you already hold for it count as paid. The patterns and tools the
  route picked stay the same until that step is done.
- **A reagent two steps need is bought:** each step's Buy counted all the reagents you have,
  so when two steps share one (Briarthorn for Rage Potion and Elixir of Wisdom), both said
  "nothing to buy" though the route was short. Your stock now goes to the steps in route
  order: the earlier step uses its share first (with the same safety margin), and the later
  step buys what's left to get. The Auctionator step list and the mini panel's Buy follow.
- **Gear versions aren't priced from other versions:** the auction house's list for one
  version of a green ("of the Eagle") can hold every version of that item, cheap ones
  included. SkillRoute now counts only the listings that show they are the version you're
  pricing, and if the list doesn't say which version a listing is, it records nothing for
  that version and keeps the AH addon's price. Before, opening the Sell tab could make the
  tooltip suggest listing at another version's much lower price.
- **Unit frames no longer show through SkillRoute's windows:** our windows sat at the bottom of
  the game windows' layer, so unit frames and similar boxes from other addons could draw over a
  SkillRoute window that wasn't the last one clicked. The windows now sit above them. A bag or
  game window you click still comes in front, as before.
- Development only: luacheck (lint plus a check that every game function SkillRoute calls
  exists on Forever build 71542) and the tests run on every pull request.

## 0.38.15

- **The window you click comes to the front:** the route window, the mini panel, the buy
  and trainer panels and the options now sit on the same layer as the game's own windows,
  so clicking one brings it in front, and a window you open comes up on top. Clicking a
  game or addon window over one of ours (bags, the profession window) brings that one in
  front, even if it doesn't come forward by itself. Action bars, unit frames and meters stay
  under our windows. The tracker stays where it was.

## 0.38.14

- **Cheap items are listed to the copper:** the suggested listing price is the lowest listing
  minus 1 copper, and under 1g it is no longer rounded down to a whole silver. A lowest
  price of 4s is now listed at 3s 99c, not 3s, so a cheap item is no longer told to go to
  a vendor just because rounding took a silver off the AH price. From 1g up the price is
  still rounded down to the silver. The disenchant average follows the same rule.

## 0.38.13

- **Shorter money amounts:** a zero copper is no longer shown, and neither is a zero silver
  when the copper is zero too, so 97g 48s 0c now reads 97g 48s and 3g 0s 0c reads 3g.
- **Make it first:** when a step is short of a material the route crafts (bolts, bars) and
  what it's made from is already in your bags, the material's row now says so, for example
  "make 5 from your Runecloth". Before, the row just showed red with no buy line, because
  there was nothing to buy.
- **Nexus Crystal:** disenchanting epic gear now always counts 1 Nexus Crystal. Gear of item
  level 61 and up showed 1-2, which made its disenchant value look higher than it is.
- **No herb or ore spots in capital cities:** the map and minimap no longer mark spots inside
  Orgrimmar, Stormwind, Ironforge, Thunder Bluff, Darnassus or Undercity, where nothing
  grows or is mined. Spots you found yourself still show.
- **For other addons:** `SkillRouteAPI` can now show the way, exactly like clicking a vendor
  name in SkillRoute: `WaypointNPC(name or id)`, `WaypointMap(map, x, y)`, `KnowsNPC` and
  `ClearWaypoint`.

## 0.38.12

- **A clearer disenchant tooltip:** each result shows its AH price as you'd list it (the
  lowest listing minus 1 copper, rounded down to the silver), then "Average DE return".
  The Best line gives that price with what you'd get after the 5% cut in brackets. Under
  it, one "Compared to" line for each other choice (AH listing, disenchant, vendor), and
  last, "Checked via" with where the prices came from and how old they are (a range when
  they differ). The "after the AH cut" and "compared:" lines are gone.
- **A narrower selling tooltip** for items that don't disenchant: "list it on the AH, 1g
  45s (1g 37s after the 5% cut)", a "Compared to" line for the other choice when there is
  one, the Sell Price total, and "Checked via" last, as on the disenchant tooltip.
- **Selling advice uses the price you'd list at:** everywhere SkillRoute chooses between
  listing, disenchanting and the vendor, AH prices count as the lowest listing minus 1
  copper, rounded down to the silver, less the 5% cut.
- **Fixed: shards, dust and other stackable goods were valued far too low** when their
  usual price was below today's listings. A Large Glimmering Shard with 489 listed from
  1g 45s said to list it at 74s. Only items sold one per auction (gear, patterns) are
  now held to their usual price; a stackable good counts at its lowest listing.
- **No more "crowded" rule:** how many are listed no longer lowers what a listing counts
  for. The "Crowded AH listings count for" option and `/sr crowded` are gone.
- **Your Enchanting route no longer changes the advice:** disenchant results it needs
  used to count at what you'd pay for them. Every result now counts at its AH price, so
  the tooltip's numbers always add up.
- **The route window's "compared" line:** when an item's lowest listing is above what it
  usually sells for, it says the AH figure is the usual price and shows that listing.
- **Listed counts for gear are complete:** looking at an item's listings now counts all of
  them, not only the first 100 (a belt with 175 listed showed "100 listed").

## 0.38.11

- **For other addons:** a read-only `SkillRouteAPI` (disenchant result of an item, its loot,
  whether it can't be disenchanted, and SkillRoute's fresh AH price), so other addons can
  value gear the same way SkillRoute does.
- **The step you're on stays put:** a small price change (one seen while you browse or
  buy on the AH) no longer switches the next step to another recipe after you've bought
  its materials, as when the last Azure Silk Cloak at 165 became Crimson Silk Vest. The
  step keeps its recipe up to where it was shown ending, unless another gets more than
  10% cheaper per point.
- The "crowded" line in a crafted item's tooltip (shopping list) now says the share your
  Crowded market setting counts, instead of always 70%.
- **"Well above usual" works again:** the Buy panel's warning shows the usual price in
  brackets, e.g. "well above usual (2s 90c)", and "usual" is your last full AH scan
  again. Since 0.38.10 a look at an item's listings (Price does one for you, and so do
  other addons' searches) had become the usual price, so a quote was measured against
  itself and never warned. The panel is a little wider so the line always fits.
- **Smoother at the AH with a sniping addon:** another addon's searches every second or two
  no longer make SkillRoute re-plan your route after each one. It re-plans at once after
  the first look, then at most once every 5 seconds, with the latest prices.
- **No "sell it to a vendor" for things vendors won't buy:** items such as Blinding Powder,
  enchanting dusts and shards, and some cookbooks have a sell price in the game's item
  info, but no vendor takes them. SkillRoute now knows which they are (309 items, from the
  game's own item flag) and suggests the AH, or says nothing when there's no AH price.
- SkillRoute's own total in item tooltips now reads "SkillRoute Sell Price:", so it isn't
  mistaken for the game's Sell Price line.
- **Prices from an AH sniping addon:** when one that shares its prices is running (it scans
  the AH every few minutes), SkillRoute uses its price for an item whenever it's newer
  than your last scan or AH addon's. Route costs and shopping lists follow the newest
  prices, re-planned at most every 3 minutes. `/sr sniper off` turns this off.
- **Each version of a green has its own price:** gear that comes in versions ("of the
  Monkey", "of the Bear") was priced at whichever version the AH showed last or the
  cheapest one, and the tooltip price changed every few seconds while a sniping addon
  browsed. Tooltips now price the version you hover on its own, from the sniping addon,
  or say "AH: no price for this version" and leave the AH out of Best. Your full scan
  keeps no shared price for such gear, and browse lists only record goods (cloth,
  herbs, anything that stacks), keeping the lowest listing.
- **Recipe tooltips advise on the recipe:** a recipe's tooltip shows the item it makes, and
  the advice could be for that item instead: Blueprint: Loom said to list it on the AH for
  3g, the Loom's price, when a vendor pays 12g for the blueprint. Where the game only
  reports the inner item, the recipe is found by the tooltip's title.
- The compared line puts its notes in one bracket: "AH 1g 13s (4 listed, below vendor)".
- **"Keep it" or sell, never both:** when your route needs an item (Vision Dust for
  Enchanting), its tooltip says "keep it" and no longer also says to list it on the AH.
- An AH price under what a vendor pays is marked "(below vendor)" in the compared line
  (usually a bid or a dump), and when the game hasn't sent an item's vendor price yet, the
  AH advice says "(vendor price not loaded yet)" instead of claiming it beats the vendor.
- **The AH has to clearly beat the vendor:** "list it on the AH" now needs at least 10% or
  1s more than a vendor pays, whichever is more (a vendor's money is certain). Closer
  calls say "sell it to a vendor", with "(too close to vendor)" in the compared line. This
  applies in tooltips and in the route window's crafted list.
- **Where the AH price comes from:** the advice to list it says where its price is from
  and how old it is, in grey: "(SkillRoute scan, 4 min ago)", "(AH addon, today)",
  "(AH search, just now)", with "sources disagree" when another price is over twice or
  under half of it.
- **Patterns, blueprints and gear priced only by your full scan** (the AH list's lowest
  listing, which can be a bid) no longer drive advice to sell them on the AH: that needs a
  real buyout from an AH addon or a search of the item. Until then the tooltip shows
  "lowest listing X (may be a bid)" and picks between the vendor and disenchanting. The
  scan's price is still used to plan routes and to buy.
- **Sell advice follows the market value:** when your AH sniping addon (or pricing addon)
  knows an item's 14-day market value, the AH price used to decide is never above it (one
  high asking price that never sells isn't a price), and a few units dumped at under half
  of it are skipped. The note then says "(market value: ...)". Buying and routes are
  unchanged.
- **Gear versions follow the AH's own list:** when the AH shows one version's listings (the
  Sell tab lists exactly the version you're posting), SkillRoute records them for that
  version, leaving out your own auctions, and its tooltip advice updates at once. The
  newer of those listings and your AH addon's reading is used, so a 74s reading from an
  hour ago no longer beats the 17s 98c on screen. Many listed at the lowest price counts
  as crowded. Bag items are matched by the game's own AH key for the slot.
- **New `/sr price <item>`** (shift-click it, or its id or name): every price SkillRoute
  sees for the item with its age, the vendor price and where it's from, disenchanting,
  and the advice, in chat. Send it when a price looks wrong.
- **Lighter while a sniping addon runs:** SkillRoute no longer re-reads the whole AH list
  on every page of its rounds (thousands of rows, each a new table). When it shares its
  prices, its rounds aren't read at all; your own searches in the AH window still are.
- **Bought cloth for bolts shows on the mini panel:** when you're short of a material the
  route makes itself (Bolt of Silk Cloth, bars), its row says what it's made from is
  waiting in the mail, e.g. "78 Silk Cloth in the mail", on a line under the row. The
  tracker says the same.

## 0.38.10

- **No more target box:** every route goes to 300 (targets set earlier are dropped). The
  skill bar shows your skill and your rank's cap.
- Gear that can't be disenchanted gets a "sell it to a vendor" line in its tooltip, even
  when soulbound, with the Sell Price for what you have under it like the other sell
  tips, or "list it on the AH" when that pays more.
- **No disenchant advice for items that can't be disenchanted:** the list of such items
  now comes from the game's own item flag (1,609 pieces of gear: enchanters' wands, PvP
  and reputation rewards, novelty and quest gear, the "Restored" set) instead of a short
  hand-made list that had Classic's ID for the Greater Mystic Wand. And if an item's
  tooltip says "Cannot be disenchanted", SkillRoute believes it, even for gear newer than
  its data.
- **New look for the route window and mini panel**, in the game's own profession style:
  the profession's picture and round icon at the top, the game's skill bar (your skill,
  faintly on to your rank's cap like rested XP, with 75 / 150 / 225 / 300 under it and
  your cap in white), the route in one bordered
  card with the scroll bar in its own, split into a section per rank ("Journeyman 75-150" with what that part costs, or how
  many nodes), and
  item icons framed in their quality colour. The mini panel matches: the same skill bar,
  the profession's icon, the profession's own background picture (as in the professions
  window), and see-through cards round the next step and what follows.
  Everything uses the game's built-in art; anything your client lacks falls back to plain
  colours, and `/sr check` lists what was found.
- **No more cut-off text:** the Buy panel is wider, so the Buy button and its price fit
  and warnings aren't cut short. Long route rows wrap onto a second line instead of ending
  in "...", the cost column shortens big amounts (from 100 gold), and long tooltip values
  wrap under their label. Every window's text is now checked against the game's font
  before each build.
- **No more stutter hovering items as an enchanter:** after every loot or craft, the first
  item tooltip used to re-plan your whole Enchanting route (a tenth of a second or more).
  It's now re-planned a second after your bags settle, outside the tooltip.
- The minimap marks are only redrawn when you move, turn or zoom, not five times a second
  while you stand still.
- All tooltips use the same layout: labels start with a capital (Location, Travel,
  Requires), what a click does is shown in green on its own line ("Click for a waypoint",
  "Right-click to skip this recipe"), and the remaining explanation paragraphs are gone.
- Mining and Herbalism step tooltips match: the title says what to do ("Mine Mithril
  Deposit", "Gather Silverleaf"), then Best zones, "Or mine" / "Or gather" for nodes that
  count the same, and "Also mine" / "Also gather" for the ones worth grabbing on the way.
- Training, rank book and rank quest tooltips are tidier: Trainer (or Vendor, Quest giver),
  Location, Travel and Requires on their own lines, without the paragraph explaining how
  trainers work.
- Skinning step tooltips are tidier: the title says what to do ("Skin level 7-10 beasts"),
  then when you get a skill-up, which beast levels you can skin over the step, and the best
  zones with how many beasts of those levels each has.
- Gathering step tooltips no longer end with the paragraph explaining how nodes are counted.
- **Expert Fishing, First Aid and Cooking books from skill 125:** the books need only skill
  125 (and level 20), so the route says "buy from skill 125" on the book's row and in the
  mini panel, and chat reminds you when you reach 125, so you can buy it on the way instead
  of stopping at the 150 cap.
- **Prices follow your own AH lookups:** searching an item, or opening it on the AH's Buy
  or Sell tab, updates SkillRoute's price for it (lowest listing, and how many are listed)
  until the next full scan. Tooltips and routes use it straight away.
- Money everywhere in SkillRoute is shown with the game's gold, silver and copper coin
  icons instead of the letters g, s and c.
- **List or sell?** Item tooltips for anything else the AH takes (cloth, meat, reagents
  you're done with, gear that won't disenchant) say whether listing it or selling it to a
  vendor pays more, at SkillRoute's AH prices after the AH's cut, with crowded markets
  counted as for crafted items. Only for items the AH can take (not soulbound,
  bind-on-pickup or quest items) and that SkillRoute's prices have seen recently. The
  first line is the price each; the second, "Sell Price:", is what all you have brings,
  laid out like the game's own line so the two compare at a glance. Its own option:
  "List or sell advice in item tooltips".
- Mini panel and next step on screen: the step's buy line is shorter and fits on one line
  beside the Buy button ("Buy 146 for ~2g 72s (90% sure)"; estimates of a gold or more
  in gold and silver).
- A pattern the route buys on the AH is on that step's **Buy** list (first), so Price finds
  it for you. Where the pattern's name isn't the recipe's (the game cooks "Mithril Headed
  Trout" from "Recipe: Mithril Head Trout"), the route says the pattern's own name to
  search for.
- Buy panel: **Price** also shows that material in the auction house's own window, so
  you can see its listings while SkillRoute gets the exact price. Buying is unchanged.
- The addon list's description no longer names another addon.

## 0.38.9

- Working Overtime: the code that reads your rank from the Legacy Tree is rewritten from
  scratch in SkillRoute's own style, and so is the minimap button. Nothing changes in game.
- **Plans and patterns are learnable at Forever's own requirement**, read from the plan
  itself. The level we had for them was Classic's: Forever re-issued many plans 25 lower
  (Plans: Green Iron Boots 145 -> 120, Runed Copper Breastplate 80 -> 55). 96 recipes are
  learnable earlier, and 16 that seemed out of reach below 300 are now in the routes
  (Imperial Plate Chest, Runic Plate Helm, Alchemist's Stone, Argent Shoulders...), which
  can make routes cheaper. The data build reports any plan where the two still differ.
- Waylaid Crates: what each accepts now comes from the game's own data instead of a
  website (the same 30 crates, the same amounts).

## 0.38.8

- **The minimap marks every node of your gathering professions** that's in the map data:
  a ring just bigger than the game's tracking blip if gathering it can raise your skill (light blue for ores, green for herbs,
  gold for your finds), a **red X** if it can't (you're too low, or you've outgrown it).
  So a tracking blip with no mark is a spot the data doesn't have. Only your own
  professions' nodes: no herb marks without Herbalism, no ore marks without Mining,
  whatever Options says. The world map still shows just your route's nodes.
- **Farming mode** (Options, Map): nodes you've outgrown get their square too, for
  gathering materials; nodes you're too low for keep the X.
- Ores are light blue on both maps (copper was hard to see on orange ground, and too
  close to the red X).
- **Gathering loops.** On a Mining or Herbalism step, **Follow loop** (on the mini panel
  and the on-screen next step) sends you round an 8-10 minute loop through the densest
  spots of that step's nodes in your zone, about twice as many spots a minute as wandering
  the whole zone (Durotar Copper: about 6.4 spots a minute). Nodes take about that long
  to come back, so the start has refilled when you're round again. It starts at the spot
  nearest you, moves on as you reach each spot (or gather one further on), and goes round
  until you press **Stop loop**. One profession at a time; it follows your route onto the
  next step's nodes as you level. No loop in your zone: the best one on your continent.
  Loops skip a lone spot that would cost more than twice an average leg to reach
  (Durotar Copper: 56 spots in 8.7 minutes, about 6.4 a minute).
- The loop has its **own arrow**, apart from the NPC arrow: both can show at once, each
  can be dragged anywhere and keeps its place after a reload. Right-click the loop arrow
  to stop the loop; clearing the NPC arrow leaves the loop going.
- The loop arrow is green on a Herbalism loop and light blue on a Mining loop, as on the
  maps.
- **Skip a spot:** Shift-right-click the loop arrow to go on to the next spot (blocked,
  already taken, a mob camp).
- **Loops follow walking routes** in 42 zones (from the game's own height data; the three
  capital cities, mostly buildings, keep straight lines): no leg crosses rocks or cliffs,
  deep water is swum (Stranglekelp loops go underwater), and the loop arrow
  leads you round the corners of each path ("around the rocks") on the way to the next
  spot; "17 of 45" still counts spots. Spots a minute are now worked out from the real
  walking distance. Elsewhere, loops avoid terrain reported as impassable. Loops also take
  at least 8 minutes where the zone allows, so nodes have time to come back.
- While a loop runs, the world map shows its path as a dashed line, and the spot the loop
  arrow points at now as a bigger dot with a white ring; it moves on with the arrow.
- **Tracking reminder:** on a Mining or Herbalism step, if the minimap isn't tracking Find
  Minerals (or Find Herbs), a red line says so above the Follow loop button (mini panel
  and next step on screen) and under the loop arrow, until you turn it on. The game
  doesn't let addons turn tracking on.
- Minimap spots: the tooltip just names what's there ("Silverleaf, Peacebloom"), like the
  world map's.

## 0.38.7

- **Smelting in the Mining route:** smelting ore gives Mining skill too (checked in
  game), so the route now has you smelt the ore you mine as you go: "~23 x Copper Vein,
  smelting the ore as you go" instead of ~80 veins for 1-65 (a vein gives ~3 ore: Classic
  data, 2-4 mines a node). Ore already in your bags comes first: "Smelt 12 x Copper Ore",
  with Craft 1 / Craft all at a forge. Only where smelting gives skill (Forever: up to 140,
  then 155-185); mining only from 140 to 155 and after 185. Each step's tooltip (and the
  tracker) also gives the other way: "or buy ~107 Copper Ore on the AH (~X) and smelt".
  The whole Mining route drops from ~339 to ~270 veins.
- Mining route: a step with an alternative node ("or Poor Copper Vein") says "+ smelt"
  instead of being cut off; the mini panel shows "Nodes in all" (not "Left to buy 0c")
  while you smelt your bag ore.
- Mining: away from a forge, the mini panel and the tracker show the vein step first; the
  ore in your bags becomes a line under it ("Smelt 12 x Copper Ore at a forge"), yellow
  once waiting would cost sure skill-ups ("soon: a sure skill-up each only until 46").
  With the Mining window open at a forge, the smelt step comes first with its Craft
  buttons.
- Mini panel: Craft buttons stay off when the recipe needs a forge, anvil or rod you
  aren't at or don't carry ("Needs: Anvil"). `/sr check` lists the API this uses.
- Mini panel: walking up to a forge (or away) with the profession window open now
  switches between smelting and mining within half a second; before, you had to close
  and reopen the window.
- Mining: Bronze, only when another of your professions' routes uses Bronze Bars
  (Blacksmithing, Engineering), and only as many as it needs. The Tin Vein steps then say
  "smelting the ore into Bronze", with how many bars, for which route, and the Copper Ore
  to buy for them (each Bronze needs a Copper Bar and a Tin Bar). Bars or ore already in
  your bags become a "Smelt N x Bronze" step with Craft buttons at a forge. Bronze is a
  chance at a skill-up from 65 to 115: with plenty of bars wanted, 75-125 drops from
  ~62 Tin Veins to ~39.
- Tooltips no longer name websites or other addons: gathering zones are just "most spots
  of this node", the shopping list says when a price was seen (not where from), and the
  Buy and Scan AH tooltips describe what they do. Nothing changes in how prices, alts or
  waypoints work.
- No other addon is named anywhere in SkillRoute now: the window header says "SkillRoute
  scan + AH addon prices", the button is "Send to AH list", and chat messages and
  `/sr check` say "AH addon", "waypoint addon" and so on.
- Mining: the Amber chunks in Teldrassil are counted as Copper Veins (they are one in
  game), so Copper Vein lists Teldrassil. Each node now keeps its top 16 zones instead of
  6, so your side's starting zones make the list (Durotar, Tirisfal, Teldrassil). With
  Mithril's spots fully counted, the route mines Mithril until 242 rather than switching
  to Dark Iron (only in Burning Steppes and Searing Gorge) at 230.
- Gathering routes start with the tool when you don't have one: "Buy 1 x Mining Pick
  (tool)", "Skinning Knife" or "Fishing Pole" (equipped), with the nearest vendor and a
  waypoint, and it's on the shopping list. From the game's own spell data, so a Forever
  item that counts (its multi-tool) counts too. Herbalism needs no tool. Crafting routes
  already did this for hammers, spanners and rods.
- Every crafting profession: the station a recipe needs comes from the game's data (811
  recipes: Anvil, Forge, Master Forge, Loom, Sewing Machine, Cooking Fire...). The step's
  tooltip says "Craft at an Anvil", the tracker "Ready to craft: at an Anvil, open
  Blacksmithing". The mini panel's Craft buttons stay off until you're at it ("Needs:
  Anvil", or a missing Blacksmith Hammer), and come on within half a second when you
  walk up, with the window open.
- Gathering spots on the world map and minimap (on by default): where the nodes of your
  Mining and Herbalism routes' current steps can spawn, both routes at once. That's the
  step's node, the ones that count the same, and the rare "when you see them" ones (on
  the Tin step: Tin Vein, Incendicite, Lesser Bloodstone, Silver Veins). Hover a spot for
  what it is. 27,828 spots in 46 zones, using the game's Find Minerals / Find Herbs icons.
- Spots you find: when you gather somewhere with no known spot of that node within about
  10 yards, it's saved (for all your characters) and shown with the others, tinted gold.
- Options has a Map tab, grouped: show gathering nodes on the world map / minimap; nodes
  to show: ores (veins and deposits), herbs (each on or off, both maps); saving finds,
  transparency (25% to start), and how many spots you've found.
- On the minimap the spots are hollow squares (copper for ores, green for herbs, gold for
  your finds), so the game's own yellow tracking blip shows through the middle; the
  game draws its blips under anything an addon puts on the minimap.
  Spots of the same kind within 15 yards are one spot, on both maps and at any zoom (the
  data has some spots twice, and herbs share spawn points): the step's node stands for
  it, and its tooltip names the others ("Also here: Peacebloom"). Zoomed out, squares
  that would still overlap share one too. The Barrens: 467 spots -> 261.
- World map spots are the map's own pins now (as its quest icons): the map places each
  one at its map coordinates, so they line up with the minimap's (they were off before),
  as the same hollow squares.
- Map spots: the nodes shown follow your Mining and Herbalism ranks, so the first answer
  right after login (before the game reports your professions) no longer sticks; squares
  are placed again when the map resizes; `/sr check` says how the world map draws them.
- World map spots: fixed the map refusing them (its pins mustn't set their own hover
  scripts; it asserted on every new one), which left only a few, misplaced.
- World map spots are small dots (dark rim; copper ores, green herbs, gold finds), and
  their tooltip just names what's there ("Silverleaf, Peacebloom"). The minimap keeps
  its hollow squares.
- With a dedicated gathering map addon loaded, SkillRoute's spots stay hidden on both
  maps (it shows the nodes); the Map tab and `/sr check` say so. Finds are still saved.
- Gathering routes in the mini panel and tracker: the step now says where to go (its
  three best zones, your faction's first), counts as a step ("13 steps left"), and the
  Craft buttons and "Left to buy" make way for "Nodes in all". A gathering step's tooltip
  says it counts nodes: one skill-up per node, however many times you gather it.
- A gathering step names an alternative needing the same skill: "Copper Vein (or Poor
  Copper Vein)" (Forever's starting-zone copper), Peacebloom's Wilted Peacebloom, etc.
- Fixed: on the full route, a gathering step's "when you see them" list ran off the end
  of the line. It now says "+ 2 more when you see them"; the step's tooltip lists them,
  with the alternatives and its zones.
- **Mining and Herbalism from Forever's own maps:** the gathering routes now use the
  herb and ore spots on WoW Forever's own maps (27,800 spots in 46 zones) instead of
  Classic spawn data. 32 nodes SkillRoute didn't know are in: Forever's Heavy Thorium
  Vein, Cold Iron Deposit, Starsilver Vein, Fool's Gold Vein, Greater Moonstone, Amber,
  Demonsage, Marefoil, Dreamroot, Moonroot and others, plus Black Lotus and the Ooze
  Covered veins (shown as "gather when you see them"). Zones are ranked by real spot
  counts: The Barrens now features for Mageroyal, Briarthorn and Bruiseweed, Mount Hyjal
  for Rich Thorium. The skill each node needs matches the game's own tables.
- Data: one of SkillRoute's data sources reorganised its Forever data; the importer reads
  the new layout. 33 materials gain vendors (no vendor lost), 36 more recipe sources and 7 more
  learn levels, NPC positions refreshed. Trainer tiers stay as checked in game: the new
  trainer tags don't reliably say which rank a trainer teaches.
## 0.38.6

- **Waylaid Crate helper:** hovering a Waylaid Crate shows every bundle it accepts at
  today's AH prices, cheapest first, which ones you already have in your bags ("Dream
  Dust: ready now"), what it pays in Merchant's Favor and the cost per Favor, a warning
  when a bundle uses something one of your routes needs, the level it needs, where to
  hand it in (Dokimi / Marcy Baker), and the one-time +50 Favor bonus if you haven't had
  it yet. Gathering crates pay 5/10/15/20 Favor, crafted crates 10/20/30/40.
- The route's Merchant's Favor note says how much reputation a pattern still needs
  ("Black Handwraps (needs Friendly, 1,000 rep)"); hover it for each pattern's Favor,
  reputation and saving, and what the Favor you're short would cost in crate materials,
  per crate tier you can use (which crates drop depends on the mobs you fight).
- Game data rebuilt for Forever build 1.60.1.71139: adds Centaur Hoofwarmers
  (Tailoring 170-180, a pattern). The other Favor recipes not in SkillRoute all need
  skill 300 to learn, so they can't give a skill-up and are left out on purpose.
## 0.38.5

- Fixed: the full route window and the options window went back to the middle of the
  screen after a reload. They now open where you last dragged them.
- **Fixed: Merchant's Favor patterns.** Forever's profession vendors in the Barrens
  (Horde) and Redridge Mountains (Alliance) sell their patterns for Merchant's Favor
  only, but SkillRoute priced about 290 of them in gold, so a route could plan on
  patterns you can't buy with gold. Now:
  - a Favor pattern costs no gold and is only used within your Favor balance, and only
    with the reputation it needs with your side's trade faction (184 of 315 need
    Friendly or Honored), Cooking's Smoothies included
  - the route says where: "Buy pattern from Jim'bek (60 Favor)", with a waypoint, and
    its tooltip shows your balance and any reputation needed
  - the shopping list shows "60 Favor" instead of a gold price
  - the route's header shows your Favor; patterns that would save gold but need more
    Favor or reputation are listed there
  - a vendor visit records the Favor price you see, which wins over the data
  Sources: see THIRD_PARTY_NOTICES.md.
- **Keep the mini panel on screen** (Options, General; off by default). Away from the
  profession window, the next step stays on screen like the quest list: see-through,
  text only. You get the step, its materials as objectives ("- 4/51 Bolt of Silk Cloth",
  "vendor", "1 in the mail"), the step's AH cost, and what comes next. It hides while the
  profession window is open (the docked mini panel takes over) and comes back when it
  closes, showing the profession you had open last. Drag its header to move it (saved),
  "-" folds it to one line, click the step for its waypoint or the full route, hover for
  the full tooltip (shown beside the tracker, never over it).
- **Notices** (Options, General; on by default): one notice in the middle of the screen,
  with a sound, when a step's materials are all in your bags ("Azure Silk Cloak is ready
  to craft"), when you reach a rank cap ("Tailoring 225 reached: Train Artisan at Daryl
  Stack…"), and when you reach your target. Watching for them doesn't re-plan the route
  on every loot; materials are counted straight from your bags.
- **More prices:** with a second AH price addon installed, items that no other scan has
  priced use its price (its latest scan's lowest price, else its market value). Your own
  scan and your main AH addon still come first. A market value is used as a price only,
  never as "for sale now", so no pattern is bought because an addon remembers one. `/sr check` lists it.
## 0.38.4

- Fixed: the trainer panel only listed recipes for skill-up steps, so a tool your route
  crafts (Runed Truesilver Rod) wasn't offered at the trainer. It's now listed, before
  the step that needs it, as "Runed Truesilver Rod (tool) - needed from 210", with a
  Learn button and in Learn all.

## 0.38.3

- **Buying panel: one-of-a-kind items** (rods, tools, AH patterns) can now be bought
  from SkillRoute's panel instead of "Search". Price finds the cheapest listing that
  isn't yours; Buy pays exactly that listing's price (if someone buys it first, the AH
  refuses and nothing is paid). Need more than one? It finds the next listing after each
  purchase, one click each. Bought items count as on their way by mail.
- Fixed: AH purchases arrive in your mailbox, and SkillRoute only counted bags and bank,
  so until you collected the mail it still listed what you'd just bought (and you could
  buy it twice). What you buy on the AH (with SkillRoute, the AH's own window or
  an AH addon) now counts as yours straight away, and opening the mailbox counts exactly
  what's in it. The mini panel shows "1 in the mail" next to a material waiting there.
- Buying panel: the "Search" note ("the AH can't quote this…") ran into the next row. It
  now fits on one line, and is only shown when too few of a stackable good are listed.

## 0.38.2

- Fixed: when the route window's footer ran to two lines (a long total with training
  costs), it covered the last step. The "planned in" timing is now left off when the
  line is too long, and if it still wraps, the list ends above it.
- "N recipes skipped: reagents with no price (scan the AH)" was shown even right after a
  scan, when scanning again can't help. After a scan it now names the reagents nobody is
  selling: "2 recipes left out: no Silk Cloth on the AH right now".
- Disenchant tooltips: "Best" now says what it beat ("compared: AH 25s (12 listed) ·
  vendor 21s 30c"), as the route's tooltips do; soulbound items say "soulbound: no AH".
  The "counts Vision Dust at buy price (your Enchanting route needs it)" note is shorter,
  on its own line, and names every material it counted (it left out ones you need less
  than one of). Long notes wrap instead of making the tooltip wider.
- When a crowded AH loses to another choice despite a higher price, it says what it
  counted as, and the share used: "AH 23s 74c (47 listed: crowded, counted as 16s 61c (70%))".
- **New option: "Crowded AH listings count for"** (30% to full price, default 70%; also
  `/sr crowded <pct>`). When 20 or more of an item are already listed, this is how much of
  the AH price counts when choosing between listing, disenchanting and selling to a
  vendor. A live example shows what it does.
- Step tooltips list what "Afterwards" was compared with one per line, so a crowded AH
  note no longer makes the tooltip screen-wide.
- Mini panel: when a step needs more than one thing from the AH, the buy line reads
  "This step: ~4g 0s 36c on the AH (90% sure)" (it said "This step: buy (90% sure): …"
  and wrapped mid-price). Away from the AH, where there's no Buy button, the line uses
  the panel's full width.
- Mini panel: a material a vendor sells but the AH has cheaper said "vendor" while the
  buy list got it from the AH. Both now use one rule, and the row says "AH: cheaper".
- Arrow: the distance line now says "First: Flight master, Thunder Bluff, 144 yd", so
  the stop on the way isn't mistaken for the NPC you're going to (the name above it).
- Shopping list: a line above the list says what its amounts mean: "need: covers bad
  luck, 90% sure (Options) · expected: the average".
- **Options in two tabs:** "General" (checkboxes, safety margin, Working Overtime) and
  "Buying & selling" (Expect to sell, Crowded AH, Prefer fewer crafts). The window was
  taller than the screen at UI scale 1 and had to shrink; now each page fits at full
  size. It opens on the tab you used last, and still shrinks if a screen is too small.

## 0.38.1

- Fixed: the mini panel's "Not learned yet" note was its own, vaguer wording ("get the
  pattern first"). It now says exactly what the full route says, from the same code
  ("Buy pattern from Naal Mistrunner (12s 0c)", AH patterns, your bank, quests), with the
  same waypoint on click.
- Fixed: the disenchant tooltip's "Disenchanting" value now matches the value "Best:"
  decides on. When a material is one your Enchanting route needs, it's counted at what
  you'd pay for it, and the line says so ("counts the Vision Dust your Enchanting route
  needs at what you'd pay").
- Fixed: "keep it" in tooltips used the average amount while the shopping list adds your
  safety margin, so the two could disagree. "Keep it" now reads the shopping list's own
  amounts, including what bolts and bars are made from, plus anything a step makes for a
  later step.
- Fixed: "Take route mats" from the bank now takes the safety margin too, so it no longer
  takes less than the shopping list says you need.
- Fixed: on a flight the arrow kept working the route out from mid-air, so it pointed
  back to the flight master you'd left, or said "walk". In flight it now points straight
  at the destination ("On a flight: the route picks up again when you land") and works
  the route out again the moment you land.
- The mini panel's buy line now says it's for this step: "This step: buy 12 (90% sure)".
- The mini panel's skill colour bands now come from the same code as the full route's.

## 0.38.0

- **"Keep it" in item tooltips:** anything one of your routes still uses (materials,
  things the route crafts and uses later such as bolts, and tools) says so in its tooltip,
  with how many: "SkillRoute: keep it. Your Tailoring route needs 17 (Enchanting: 4)".
  So it isn't sold to a vendor or listed by mistake. Options: "Mark materials my routes
  need in item tooltips".

## 0.37.0

- **Disenchanting in item tooltips:** any weapon or armour (not only crafted items) shows
  what it disenchants into from Forever's own brackets, what that's worth at today's AH
  prices after the cut (a lower bound, named, when a material has no price), and
  SkillRoute's advice: disenchant, list it, or sell it to a vendor. It counts materials
  your Enchanting route needs and soulbound items. Options: "Disenchanting in item
  tooltips". Enchanters' wands are excluded; new Forever rares without data say so.
- Forever has **no Enchanting skill requirement** for disenchanting (checked in game: an
  item level 55 green at skill 170), so SkillRoute no longer says "needs Enchanting N".
- Buying panel: sized to what it lists; a bought material shows what you paid.
- Fixed (buying panel): more than 10 materials (a full shopping list) couldn't all be
  reached; there are pages now. A purchase made in the AH's own window was counted as
  the panel's. "Can't quote" now says why (not stackable, or too few listed).
- Fixed (arrow): standing at a flight master, it re-planned 20 times a second; it now
  says "Flight master, ...: here" and checks for the next leg once a second.
- **Selling advice knows the competition:** SkillRoute's scan now keeps how many of each
  item are listed. "Afterwards" and the shopping list show it ("List on the AH, 1g 20s
  each (12 listed)"), and when a market is crowded (20+ listed, and 3x what you'd sell)
  the AH counts for 70% when choosing, so the vendor or disenchanting can win.
- Fixed: the shopping list's "Crafted items in your bags" only appeared with an AH addon
  installed; SkillRoute's own scan now counts.
- **Take route mats** checks your bags: it moves no more stacks than fit, reports what
  actually arrived (a moment later), and says "Your bags are full: N stacks stayed in the
  bank" when something didn't.
- Fixed: a Mining trainer showed an empty "your route here" panel.
- NPCs inside dungeons (Annora in Uldaman, Blackrock Depths and Dire Maul vendors...) now
  have a location: the dungeon's entrance, from the game's own data, with a note. The
  route used to say "no Artisan trainer known" for Annora.
- **The arrow follows the route:** when the fastest way starts with a flight, boat or
  zeppelin, it points at the flight master or dock first ("Flight master, Thunder Bluff,
  240 yd"), then works out the next leg when you get there or arrive somewhere new, and
  points at the NPC on the last leg. A hearthstone first says "Use: Hearthstone".
- The arrow's text is the same every time: name, distance (or "On another continent"),
  and "Fastest: ..." (flight, boat, or walk), also for NPCs you visited yourself.
- Mini panel: click a trainer, book or quest step, a recipe you haven't learned, or its
  "learn it at ..." note, for a waypoint (a recipe you know still opens).
- Fixed: the full route window, opened with **Full route**, stayed on the old profession
  when you switched (e.g. Enchanting to Tailoring). It now follows.
- **No addons needed any more.** AH and waypoint addons are still used when installed, but
  SkillRoute now does both jobs itself:
  - **Buying:** without an AH addon, **Buy** (and **Buy shopping list**) opens a panel beside
    the auction house. For each material: **Price** gets the AH's exact total for the
    amount you need, then **Buy** pays exactly that. A price that changes needs a new click;
    nothing is bought without one. Items that aren't stackable get **Search** instead.
  - **Waypoints:** without a waypoint addon, clicking a trainer or vendor shows SkillRoute's own arrow
    with the distance (green ahead, red behind) and "Arrived" when you get there; on
    another continent it says how to get there. Drag to move, right-click to clear. The
    game's map pin is set too.

## 0.36.0

- **Your other professions help:** when one of your other professions can make a material
  this one uses (a miner smelting Mithril Bars for Blacksmithing, a tailor's bolts...), and
  making it is cheaper than buying, the route counts it that way. The shopping list says
  "Make 12 x Mithril Bar (Mining: Smelt Mithril)", and uses the ore you have first.
- Bars, bolts and other craftable materials you already own are used before making more
  (before, the shopping list could ask for ore for bars you already had).
- **Buy without an AH addon:** the Buy buttons now also work without one: they
  search the auction house's own search box for the step's materials, one per click
  ("Next 2/3"), and chat says how many you need. With an AH addon installed, Buy still
  fills its shopping list as before.
- Tools you craft (e.g. the Runed Golden Rod) get a **Buy** button for their materials, on
  the mini panel and the full route, and "To buy" works for them too.
- Fixed: a maxed profession (300/300) looked for a route to 301 and found none. It now
  says it's maxed (and the full window no longer keeps the previous profession's rows).
- Fixed: the mini panel listed a tool again under "Then" when a later step also needed it.

## 0.35.0

- The full route window steps aside while Options is open and comes back when you close
  it; Options always draws on top.
- **SkillRoute's own AH scan:** a **Scan AH** button (and `/sr scan`) while the auction
  house is open reads the lowest price of everything listed in one search. An AH addon is
  no longer required for prices. The button sits on the auction house window's title bar
  (and on the full SkillRoute window) and shows the scan's progress.
- **Prices for the amount you need:** after the full read, one search per material your
  routes buy prices *all* of it along the price ladder, not just the cheapest listing
  (Options: "Price the amounts I need", on by default). The button shows "Pricing 7/18";
  closing the AH partway keeps what was priced. It looks up each material's AH item info
  before searching it (searches for items the AH hadn't looked up were often ignored), so
  first searches now nearly always answer. `/sr scanlog` sums up the last scan's searches.
- The scan sends each request the moment the AH allows it (no more 0.3 s polling), and the
  finish line says where the time went (pages, waiting, answers).
- **Freshest price wins:** per item, SkillRoute uses whichever is newer, its own scan or
  your AH addon's.
- **What you paid:** AH purchases of stackable goods are remembered. An item that isn't on
  the AH now is priced at what you last paid (within 30 days). Hover an item in the
  shopping list to see its price, where it came from and how old it is, and what you paid.
- **Mini panel** docked to the profession window: the next step, its materials (have /
  need), **Craft 1** and **Craft all**, the two steps after it and what's left to buy. It
  opens instead of the full window (Options: "Dock a mini panel"); **Full route** opens it.
- Fixed: a recipe recorded as known once (e.g. the Runed Golden Rod) stayed known even
  when the profession window lists it as not learned. The window's answer now wins.
- Fixed: the mini panel showed 0 of every material (so no Craft buttons) on clients
  without the old GetItemCount; the bank button had the same problem.
- Mini panel: hover the step for the full route's tooltip; an **Afterwards** line says
  what to do with what you make; when you're short of materials it says how many to buy
  (with your safety margin, the same amount the **Buy** button sends) and what that costs.
- Fixed: the trainer panel's Learn buttons stayed disabled at the right skill (the
  client reports learnable recipes differently); it now goes by your skill and level.
- The mini panel docks past the profession window's side tabs; drag it anywhere
  (remembered), right-click it to dock again. Tools you craft get Craft buttons and say
  which trainer teaches them.
- **At the trainer:** a "your route here" panel lists the recipes this trainer has that
  your route uses, with the skill range each is for, the cost, **Learn** and **Learn all**.
- **Rank-up reminder:** when a profession hits 75, 150 or 225 and your target is higher,
  SkillRoute says what to do next (trainer, book or quest), where, and how far.
- **At the bank:** **Take route mats** moves what the next 3 steps of each of your crafting
  professions still need from the bank into your bags (whole stacks). Works with bank tabs and with bag addons that
  replace the bank window: it docks above the bank window you can see, or floats where you
  can drag it. `/sr bank` shows what it found.
- **Essences:** 3 lesser = 1 greater, so each is priced at the cheaper form, and the
  shopping list says when to buy the other one and split or combine.
- **Working Overtime is read from your Legacy Tree** (at login, after loading screens and
  when you change it), so there's no slider any more. `/sr overtime <pct>` is only used if
  the tree can't be read.

## 0.34.1 (beta)

- Options: the two route sliders are reworded so they no longer read like a charge.
  - **Expect to sell what you make** (was "Count crafted items as sold on the AH"): the
    value reads "45% of AH price", with a caution about listing many at once.
  - **Prefer fewer crafts** (was "What a craft's time is worth"): the value reads
    "up to 44s"; nothing is ever charged.
  - Both have end labels and a live example that changes as you drag, so you can see
    where the choice flips.
- **Shopping list safety margin** explained: the value reads "90% sure", with end labels
  and a live example of how much extra it buys.
- **Working Overtime** is now saved per character (it's a talent); your current value
  moves to the first character you log in with.
- Options: separators between options; the caution sits right under its example.
- Fixed: the Options button (and /sr before a profession window was opened) needed two
  clicks the first time.

## 0.34.0 (beta): first public release

SkillRoute Forever plans the cheapest way to level any profession in WoW Forever, from the
game's own recipe data and your AH prices.

- Routes for every crafting profession (Alchemy, Blacksmithing, Enchanting, Engineering,
  Leatherworking, Tailoring, Cooking, First Aid), planned per skill point with real
  skill-up chances, using what's in your bags, bank and on your alts.
- Trainers, vendors and quest givers by name and location, nearest for your faction, with
  travel time (flight paths, boats, zeppelins, hearthstone) and click-to-waypoint (a waypoint
  addon or the map pin).
- Forever's rules: trainers teach the rank below their title and only from its skill level;
  rank-ups by book or quest where Forever does it that way; character-level warnings;
  specialization recipes only if you have the spec.
- Patterns from vendors of your faction or the auction house, with reputation checks;
  patterns you already own count as free.
- Tooltips: cost per craft, the levels where a recipe is orange / yellow / green, why it
  was picked over the next best, where to learn it, and whether to sell, disenchant or
  vendor what you make.
- Shopping list with a safety margin; at the auction house, a Buy button per step sends
  its materials to your AH addon's shopping list, with the amounts you need.
- Farming spots for Cooking ingredients the AH doesn't have; Mining, Herbalism, Skinning and
  Fishing routes with zones sorted by faction.
- Minimap button, options window, `/sr check` self-test.

Known limits: Forever is new, so some trainer, vendor and drop data is still being
confirmed; opening a trainer or vendor window corrects it for you. Some names are
English-only.
