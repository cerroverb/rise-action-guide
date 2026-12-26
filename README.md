Rise Action Guide is a REFramework script for Monster Hunter Rise: Sunbreak that shows which moves can follow the one the hunter is doing, with their buttons, for all 14 weapons. It works everywhere, in the village, the hub, quests and the training area, and the move just done is shown to the left of the list. It is modeled after the action guide in Monster Hunter World and Monster Hunter Wilds.

- The list is drawn with the game's own text and button icons, and move names come from the game's own text.
- Switch skill moves are checked with the game's own check, so only the moves of the equipped switch skills are listed.
- Moves that depend on the weapon's state are listed only while they are available, for example a gunlance with no shells or a bow charge level.
- Moves that need stamina are hidden while stamina is too low, using the game's own check.
- Bowgun names come from the game's Hunter's Notes controls and switch skill list, since the bowgun move data has no names of its own.
- The list can be hidden in the training area, which has its own move log.

Made for the Steam version of the game, version 16.0.2. Needs REFramework (https://github.com/cerroverb/REFramework-HDR/releases or https://github.com/praydog/REFramework). Install the release zip with Fluffy Mod Manager by dragging it into Fluffy and enabling it under Manage Mods, and uninstall it there too.

To install by hand, copy the reframework folder from the zip into the game folder, next to MonsterHunterRise.exe. Files can be copied while the game runs and apply on the next start. To uninstall by hand, delete reframework/autorun/rise_action_guide.lua and the folder reframework/data/rise_action_guide.

The settings are in the REFramework menu (Insert key by default) under Script Generated UI, Rise Action Guide, and are saved to reframework/data/rise_action_guide_config.json. The settings menu is in English or Japanese, following the game's language unless one is picked under Language.

The list sits at the top right of the screen, where the game shows the target camera icon, so the mod hides that icon by default. To get the icon back, untick "Hide the target-camera icon (top right)" and move the list with "Distance from right edge" and "Distance from top" under List. "Text size" under List makes the list smaller or larger, and "Show the action guide" turns the whole guide off.

The move tables in reframework/data/rise_action_guide were generated from the game's state machine files.

Licensed under the GNU General Public License version 3 or later, see LICENSE.
