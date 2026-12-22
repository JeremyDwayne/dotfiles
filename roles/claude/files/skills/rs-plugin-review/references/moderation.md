# Moderation

Read during step 5 when the change adds or alters a feature a player sees, a game interface the plugin touches, or a doc. The rules live in the `runescape-plugin-api` skill's `references/guide/submission-guidelines.md`. This file holds the review questions.

Classify each feature in the change as Allowed, Subject to review or Prohibited, and put the class in the report. A prohibited feature is a BLOCKER. A subject-to-review feature with no plain explanation in the plugin's description is MINOR. The description lives in the repo README until submission, then in the mod.io listing too.

- Does it act for the player, by sending input, choosing an option, clicking, or adding a menu entry that sends an action? Prohibited.
- Does it show anything the player could not see or know, such as hidden or future state, an NPC's next attack or target, or a timer for a mechanic the game never shows? Working it out counts too: an NPC's target from the way it faces, or an attack from its animation. Prohibited, unless it matches a display the game already has for other content. For every piece of combat information shown, name the visible source in the game: a native panel's icons, the vars behind a native overlay, the game's own tooltips.
- Does it change a game interface? Hiding and recolouring are customisation. Unhiding hidden components is prohibited. So is moving or resizing the click zones of action bars, inventory, worn equipment, familiar interfaces or 3D components. A transparent interface that still takes clicks changes its effective click zone, so report it.
- Is it a combat overlay, an enemy timer or combat state? Subject to review. A recommendation such as "use X now" gets stricter review than a display. A reminder says a state is ending and names no key to press. A time the plugin works out itself, such as a debuff's from its cast, is called that in the changelog.
- Does it read another player's information? Subject to review. Exporting it is prohibited.
- Does it need a permission? Every permission used is declared in `plugin.json`, and HTTP goes only to the manifest's `urls`. Data sent off the device needs the adequacy case in the description, per `references/guide/submission-adequacy.md`.
- Can a brand-new player follow the README? It says what each element shows, how to open the options, and what the plugin reads, in short plain sentences that name no source files. A user-visible change that leaves it stale is MINOR.
- What does the submission zip hold? Build it with the repo's script and list it. Anything beyond `main.lua`, `plugin.json`, the Lua modules and `resources/` is a BLOCKER, and so is a release path that zips by hand.
- Does any file name an id by a bare number? Sprites, interfaces, components, structs and varbits go through `id`, `var` or config names. Search the drawing code as well as the data files. A bare id is MAJOR. A varbit read as a mask on its base var is MINOR.
- Does a data file list more than the plugin uses? In a combat HUD that includes skilling potions, teleports, League relics and minigame shouts. So does a search that offers every item the client holds. BLOCKER.
- Does any name in the code belong to purchases, banking or account security? Vars count as much as interfaces, and so does one read for a harmless value: `WOF_TRH_SERVER_RUNEDAY` gives the date and belongs to Treasure Hunter. Search for `MTX`, `WOF`, `TRH`, `RUNECOIN`, `LOYALTY`, `PREMIER`, `SUBSCRIBE`, `BANK`, `PASSWORD` and `AUTHENTICATOR`. BLOCKER.
- Does the repo's changelog cover everything since the last approved version, not the last tag? It says what changed for players and what a moderator would ask about, such as a new image, a moved game interface or a new thing read. MINOR.
- Does anything saved hold another player's name or data, including a key derived from a name? BLOCKER, and old saved data needs a load that wipes it.
- Do the defaults match the game: player lifepoints red, enemy green, prayer purple, channels blue, vertical texture? A different default is MAJOR.
- Does hiding a game interface hide anything else with it, such as windows tabbed into the same frame, or a control the player needs, such as Leave Group? BLOCKER.
- Does a hover-only element, such as a tooltip on a HUD icon, open over the game in play? MINOR; gate it behind a modifier key.
- Does the plugin's copy use a game term for something else, such as "auras" for buffs? MINOR.
- Can a moderator follow the code? Each module's first comment says what it does and how it is used. A comment explains a non-obvious client trick, such as alpha instead of hidden, in game terms. The repo's client notes list each client behaviour the plugin depends on, with no dates, sources or history. Generated, minified or obfuscated code is rejected.

## Named ids, after a game update
- Does every required name, such as an interface or component a handler reads, stop the plugin at load when the client lacks it, checked before any module that reads it loads? A name that goes nil and reaches a hot path raises every tick: BLOCKER. Settle it with a fake client scenario that removes one name from each module that reads ids at load.
- Do spec fixtures use the shipped key types? Struct keys became config name strings while specs kept numbers, and a sort comparing a string with a number passed every spec and raised in the game.
