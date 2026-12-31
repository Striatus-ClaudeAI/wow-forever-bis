# WoW Forever BiS

Best-in-slot lists for WoW Forever: https://striatus-claudeai.github.io/wow-forever-bis/
The lists are the ranking of the **Forever Leveling BiS** addon by Thunder (used with the author's permission).

## In-game addon (WowForeverBiS)

The site's lists in World of Warcraft, in `addon/WowForeverBiS/` (download: `addon/WowForeverBiS-<version>.zip`,
e.g. `WowForeverBiS-1.23.1.0.zip`, the "Download addon" button on the site).

- **Install:** extract the zip into `World of Warcraft\_forever_\Interface\AddOns` (you get a
  `WowForeverBiS` folder), restart the game.
- **Use:** `/wfbis` (or `/bislist`) or the minimap button. The window looks like the site, on a black
  background: a top bar with class and spec (stars as on the site), tiers, faction, "Highlight a dungeon",
  the BiS points progress and "BIS Collected n / m"; the source chips with the site's filter states (shown,
  changed on the site); two columns of slots with BiS, 2nd best and up to 4 alternatives with Forever
  Leveling BiS points, checks on collected items, "Guides disagree" / "BiS hidden" / "done" flags; a middle
  panel where the hovered item's tooltip docks (with where it comes from) and the website box; and the
  Dungeons panel (what each dungeon and other source gives; click one to highlight its items and list
  them by boss). Movable, Escape closes it, `-` / `+` in the top bar size it (it fits a 1920 x 1080 screen at
  the default UI scale). Battleground reputation rewards are in the lists; PvP rank items (honor gear) only
  when "PvP Rank Items" is on, as on the site.
- **Collected items:** an item counts as collected while this character has it: worn, in the bags, or in the
  bank (as it was the last time the bank was open; moving an item from the bank to the bags keeps it). Sold,
  destroyed or traded away, it is no longer collected. Per character, updated by itself on login and whenever
  gear or bags change; nothing is marked or unmarked by hand. `/wfbis scan` checks again, `/wfbis minimap`
  hides the button.
- **Settings come from the site:** filters, saved filters, Custom lists, "Guides disagree" picks and PvP Rank
  Items are changed only on the site. The addon shows them as they came ("Settings from the website, <date> -
  change them on the site"); browsing other specs and tiers there is fine.
- **Codes, both ways** (the site's side panel has an *In-game addon* box: Download addon, Copy to addon, and a
  field *Insert from addon* with OK; the window has Copy for website and Paste from website):
  - *Game to site:* "Copy for website" (or `/wfbis export`, or right-click the minimap button) copies what
    this character has now and the items it had before but no longer has. Paste it into *Insert from addon*
    and click OK (or *BIS Collected > Backup > Restore from code*); needs your profile code, like any change.
    The site marks
    the items the character has, unmarks the ones it no longer has, and leaves items the addon never saw as
    they are ("3 added, 1 removed").
  - *Site to game:* "Copy to addon" on the site (no code needed) gives, per spec and tier, your source
    filters, PvP Rank Items, Custom list on/off, Custom lists and "Guides disagree" picks. In game: "Paste
    from website" (or `/wfbis paste`) replaces the addon's settings with the site's, so the window shows the
    same lists as the site. It carries no collected items: those come from the game.
- **Building:** `app\build-addon.ps1` writes `addon\WowForeverBiS\Data.lua` from `data\data.js` and zips the
  folder into `addon\WowForeverBiS-<version>.zip` (older versions' zips are removed; `data\addon-version.js`
  tells the site the name). **Releases:** GitHub releases the addon by itself once a new Forever Leveling BiS version is on the
  site (`.github/workflows/addon-release.yml`, after `app\addon-check.ps1` has passed). Our own changes in between do
  not make a new addon each time (not `app\fetch.ps1`, not the daily GitHub job): run it by hand when enough has
  changed; the addon's lists then catch up with the site's.
  The zip is only rewritten when the addon's files change.

### Versions and the code format

- **Version:** the same on the site (*In-game addon* box) and in the addon (its window, `## Version` in the `.toc`):
  "Version: 1.23.1.0" = the Forever Leveling BiS version the lists come from (1.23.1, from `app/flb-items.json`) + our own
  number. That one starts at 0 for each new Forever Leveling BiS version, and `app\build-addon.ps1` raises it by one on
  each release run where any of the addon's files changed (its code or its lists). (Up to December 2026 it was 1.02 to 1.18.)
  `addon/version.json` keeps it, `Version.lua` and `data/addon-version.js`
  carry it. The lists' date and rank version are still in `Data.lua` and `/wfbis version`. The code format is
  `fmt` (`CODE_FMT` in `app/index.html`, `ns.FMT` in `Core.lua`; now 1).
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