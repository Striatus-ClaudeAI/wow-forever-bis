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
- **Collected items:** marked by themselves from what you wear and carry (on login and whenever bags or gear
  change) and from the bank whenever you open it, per character. Right-click an item to mark / unmark it by
  hand (an item you unmark stays unmarked). `/wfbis scan` checks again, `/wfbis minimap` hides the button.
- **To the website:** "Copy for website" (or `/wfbis export`, or right-click the minimap button) gives a
  code; on the site open *BIS Collected > Backup*, paste it and click *Restore from code* (needs your profile
  code, like any change). It adds that character's collected items to its class; nothing is removed.
- **Building:** `app\build-addon.ps1` writes `addon\WowForeverBiS\Data.lua` from `data\data.js` and zips the
  folder. `app\fetch.ps1` runs it at the end, and the daily GitHub job runs it before it saves, so the zip
  always has the lists the site shows. The zip is only rewritten when the addon's files change.
