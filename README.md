Rise Action Guide is a REFramework script for Monster Hunter Rise: Sunbreak that shows which moves can follow the one the hunter is doing, with their buttons, for all 14 weapons. It works everywhere, in the village, the hub, quests and the training area, and the move just done is shown to the left of the list. It is modeled after the action guide in Monster Hunter World and Monster Hunter Wilds.

- The list is drawn with the game's own text and button icons, and move names come from the game's own text.
- Switch skill moves are checked with the game's own check, so only the moves of the equipped switch skills are listed.
- Moves that depend on the weapon's state are listed only while they are available, for example a gunlance with no shells or a bow charge level.
- The list can be hidden in the training area, which has its own move log.

Known issues

- Bowgun names come from the game's Hunter's Notes controls and switch skill list, since the bowgun move data has no names of its own. A few bowgun moves aren't listed yet, like the heavy bowgun's charged shot, and the light bowgun shows Reload even with Elemental Reload equipped.
- Stamina is not checked, so a move that needs stamina is listed even when it cannot be done.

Made for the Steam version of the game, version 16.0.2. Needs REFramework (https://github.com/cerroverb/REFramework-HDR/releases or https://github.com/praydog/REFramework). Install the release zip with Fluffy Mod Manager by dragging it into Fluffy and enabling it under Manage Mods, and uninstall it there too.

To install by hand, copy the reframework folder from the zip into the game folder, next to MonsterHunterRise.exe. Files can be copied while the game runs and apply on the next start. To uninstall by hand, delete reframework/autorun/rise_action_guide.lua and the folder reframework/data/rise_action_guide.

The settings are in the REFramework menu under Script Generated UI, Rise Action Guide, and are saved to reframework/data/rise_action_guide_config.json.

The move tables in reframework/data/rise_action_guide were generated from the game's state machine files.

Licensed under the GNU General Public License version 3 or later, see LICENSE.
