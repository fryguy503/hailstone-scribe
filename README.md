# Scribe

Scribe is a Hailstone Lua add-on for the Modern UI. It compares scrolls across characters, shows missing spells and tracks shopping costs. It reads the connected client's observations and draws spell and item icons from the player's local game assets. It never buys, transfers or scribes an item.

## Install

1. On Hailstone’s login screen open **Add-ons**. Paste `https://github.com/fryguy503/hailstone-scribe` into **Install from a link** and select **Look**.
2. Review the permissions and choose **Install**. Enter the world using the Modern UI and run `/lua run scribe`.
3. Use `/scribe` to toggle the window. Start the script on each character to save their book and carried scrolls for later comparisons.

[Release downloads](https://github.com/fryguy503/hailstone-scribe/releases/latest) · [Report an issue](https://github.com/fryguy503/hailstone-scribe/issues)

## Manual installation and permissions

1. Put the [scribe folder](scribe/) in your **Hailstone data folder** under `scripts/lua/`. The entry point must be `scripts/lua/scribe/init.lua`. Alternatively, extract the release ZIP into that exact folder. Keep the `ui/modern/` subfolder intact.
2. Use Modern on a server that permits player scripts with `read`, `ui` and `commands`. Scribe requires the `Me` root for the book. Merchant offers, zone names and ranks also use `Merchant`, `Zone` and `Spell` when available. Server policy applies.
3. In a zone run `/lua run scribe`. The window opens immediately. The script continues collecting observations when the window is closed. Use `/lua stop scribe` to stop it. Run it on each character whose book and carried scrolls you want to compare.

| Command | Result |
| --- | --- |
| `/scribe` | Toggle the window |
| `/scribe show` | Open the inspector |
| `/scribe <name or ID>` | Find a spell in the class catalog or resolve an exact spell ID |
| `/scribe book` | Open the missing-spell browser |
| `/scribe shop` | Open the shopping list |
| `/scribe refresh` | Refresh the current observations and request a save |
| `/scribe scan 90000` | Example for an extended server. Raise the session's catalog scan limit to 90,000 |

## Interpreting results

- **Inspector.** Inspect an item with a scroll effect or put it on the cursor. The library also includes spells from observed books, inventories and merchants. Select a character to open their book. Eligibility compares the exact spell ID, class level and available item class mask. This is a planning aid. Custom restrictions or a server's rules for replacing ranks can affect the actual result.
- **Spellbook.** Class filters the saved character menu. Search or filter by rank, level range and status. The completion figure counts exact spell IDs at or below that character's level. **Class catalog** scans the client's spell records from 1 through the stock RoF2 limit of 45,000 in small batches. It excludes skills and records with no usable class level. Catalog matches are candidates and may include unobtainable spells. **Observed spells** limits the count to spells actually seen in books or on scrolls. Neither mode can prove that a server offers every spell. Direct observations and exact ID lookups can include extended IDs.
- **Shopping.** Open a merchant and allow time for the stock to arrive. Browse vendors to compare offers. Each price and stock observation has its own age. Earlier offers can remain visible after a partial stock update. The estimate uses the lowest unit price seen per spell, excludes checked rows, deducts carried copies and counts unknown prices separately. It assumes the quoted quantity can be purchased. Other characters’ bags are informational. Hover a row to see additional copies, vendor details and stock.
- **Freshness.** Books at least 24 hours old are stale. Missing data stays unknown. Neither establishes a missing spell. Inventory has a separate timestamp and covers general inventory and bags, excluding banks, shared banks and the cursor. The available class-level array covers the 16 stock classes.

## Local data

The script stores observed IDs, quantities, character names, class and level, vendor quotes, timestamps and list edits in `scripts/config/scribe/`, grouped by saved server profile and world name. Unsaved profiles run in memory. A renamed profile starts a separate history. The script does not store addresses, account credentials, icon files or the client spell table.

The script normally polls bags every four seconds, books every ten seconds and open merchants every five seconds. It requests saves on startup, on shopping edits, during session changes and about once a minute. Use **Refresh** before stopping to save recent observations. Concurrent sessions merge snapshots when saving. An interrupted process may leave a `.lock` directory. Inspect it only with all instances stopped. A damaged snapshot stays untouched.

## Build and check

Run `./package.ps1` with PowerShell, Python and `luac`. The script uses the read-only Hailstone `upstream/main` packager from the sibling checkout. Pass `-Client`, `-Ref` or `-Python` for other paths or revisions. The packager creates a ZIP of the six runtime Lua files and an unsigned manifest under `dist/`. Published releases add a signature to the manifest.

From this directory run `lua tests/source_test.lua`, `lua tests/storage_test.lua`, `lua tests/ledger_test.lua`, `lua tests/runtime_test.lua` and `lua tests/window_test.lua`. These use deterministic stand-ins for client observations, storage and input. For live verification, inspect an item, visit a merchant, compare two characters on one server, then verify a different server has an independent list.
