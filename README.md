# WoW Forever BiS

Best-in-slot lists for WoW Forever: https://striatus-claudeai.github.io/wow-forever-bis/
The lists are the ranking of the **Forever Leveling BiS** addon by Thunder (used with the author's permission).

## In-game addon (WowForeverBiS)

The site's lists in World of Warcraft, in `addon/WowForeverBiS/` (download: `addon/WowForeverBiS.zip`,
the "Download in-game addon" button on the site).

- **Install:** extract the zip into `World of Warcraft\_forever_\Interface\AddOns` (you get a
  `WowForeverBiS` folder), restart the game.
- **Use:** `/wfbis` (or `/bislist`) or the minimap button. Class, spec, tier and faction (your own by
  default), per slot BiS, 2nd best and up to 4 alternatives with Forever Leveling BiS points, tooltips and
  where each item comes from. Battleground reputation rewards are in the lists; PvP rank items (honor gear)
  only with the "PvP Rank Items" box ticked, as on the site.
- **Collected items:** an item counts as collected while this character has it: worn, in the bags, or in the
  bank (as it was the last time the bank was open; moving an item from the bank to the bags keeps it). Sold,
  destroyed or traded away, it is no longer collected. Per character, updated by itself on login and whenever
  gear or bags change; nothing is marked or unmarked by hand. `/wfbis scan` checks again, `/wfbis minimap`
  hides the button.
- **Settings come from the site:** filters, saved filters, Custom lists, "Guides disagree" picks and PvP Rank
  Items are changed only on the site. The addon shows them as they came ("Settings from the website, <date> -
  change them on the site"); browsing other specs and tiers there is fine.
- **Codes, both ways** (the site's side panel has an *In-game addon* box: Download addon, Copy for addon, and a
  field that applies a pasted code by itself; the window has Copy for website and Paste from website):
  - *Game to site:* "Copy for website" (or `/wfbis export`, or right-click the minimap button) copies what
    this character has now and the items it had before but no longer has. Paste it into the site's box (or
    *BIS Collected > Backup > Restore from code*); needs your profile code, like any change. The site marks
    the items the character has, unmarks the ones it no longer has, and leaves items the addon never saw as
    they are ("3 added, 1 removed").
  - *Site to game:* "Copy for addon" on the site (no code needed) gives, per spec and tier, your source
    filters, PvP Rank Items, Custom list on/off, Custom lists and "Guides disagree" picks. In game: "Paste
    from website" (or `/wfbis paste`) replaces the addon's settings with the site's, so the window shows the
    same lists as the site. It carries no collected items: those come from the game.
- **Building:** `app\build-addon.ps1` writes `addon\WowForeverBiS\Data.lua` from `data\data.js` and zips the
  folder. `app\fetch.ps1` runs it at the end, and the daily GitHub job runs it before it saves, so the zip
  always has the lists the site shows. The zip is only rewritten when the addon's files change.

### Versions and the code format

- **Versions:** the lists' date and rank version (`fetchedAt` / `rankVersion` of `data/data.js`) are in the
  addon (`Data.lua`, its window, `## Version` in the `.toc`, `/wfbis version`) and on the site (*In-game
  addon* box). The code format is `fmt` (`CODE_FMT` in `app/index.html`, `ns.FMT` in `Core.lua`; now 1).
- **Format:** base64 of compact JSON, the same envelope both ways: `{fmt, from: "addon"|"site", data, rv}`.
  Addon codes add `v` (addon version), `ownedBy: {Class: [itemId...]}` (has now; the same shape as the
  site's backup code, which the backup Restore also takes) and `gone: {Class: [itemId...]}` (had, no longer
  has). Site codes add `at` (when copied), `spec, tier, sheets: {"spec|tier": {f: {filters}, c: 1 (Custom
  list on), g: {slot: "iv"|"method"}}}, custom: {spec: {tier: {slot: [itemId|null...]}}}` and no items.
  Items are item ids (stable across list updates). Each side refuses its own code with a message saying
  where to paste it.
- **Compatibility rules:** readers ignore fields they do not know, fill missing ones with defaults, and skip
  classes, specs, tiers and slots they do not have (the message says what was skipped). Only a code with a
  newer `fmt` than the reader knows is refused, with a message saying which side to update. When the code's
  lists (`data` / `rv`) differ from the reader's, the code is still applied and a notice says which side is
  older (download the new addon, or reload the site). So: add fields freely; bump `fmt` (on both sides) only
  for a change that older readers would get wrong.