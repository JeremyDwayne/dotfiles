# Game UI

Read during step 5 for any change a player sees or touches. The picked mock sets the look; read it when the plan links one. These are the behaviours a static mock never shows.

## Accessibility first

- Colour vision: no signal relies on red against green, green against brown, blue against purple, or light green against yellow alone. Pair the colour with text, position, shape, line style or an icon.
- Contrast: light on very dark or dark on light, never mid tones on mid tones. Text over the game world gets a shadow or a dark backing. Text over a bar fill changes colour once the fill passes under it.
- Size: nothing smaller than `NOTOSANS_10` or `NOTOSANS_BOLD_10`. Numbers read mid-fight use a 13 pt font or larger. The API skill's `references/observed/fonts.md` lists the ids.

## Over the game world

- HUD elements let clicks through to the world unless they are controls. A HUD that swallows clicks makes the player miss a walk or an attack. Hover hooks still fire on components with `clickthrough = true`.
- Alpha 0 is not hidden. A transparent game interface still takes the clicks it took before; report it as a click zone change.
- Positions anchor to fractions of the game window through `SetPos` anchors, so a resize keeps elements on screen. Anything movable has a reset to defaults.
- HUD text stays where its setting puts it. A tag, keybind or count that does not fit draws over it, and nothing moves, shrinks or is cut to make room.
- The HUD updates on the tick and holds still at rest. Motion marks a game state with an end, per frame-budget.md's "Idle handlers", and a flash can be turned off.

## Input

- Every drag ends. The client sends `ONRELEASE` as soon as the cursor leaves the pressed component, so a drag keeps that component under the cursor. It sends none to a component that hid under its press, nor after a right click, which opens the game's menu, as `MiniMenu.IsOpen()` tells. ESC cancels, and closing or hiding the window mid-drag clears the drag state.
- Whatever the player holds, types in, hovers or has open survives an interruption. In the middle of each, try another mouse button, on it and on anything else that takes a press, the game's menu, ESC with a second window of the plugin open, the wheel before and after the mouse has moved, the window closing, a redraw from a game event, the thing itself deleted, hidden or built again, a profile switch, the world map and shutdown. What was held goes back or is saved once, nothing else moves, no handler raises, and the next press works.
- One mouse holds one thing, so one module holds every press and knows what is held. A part that holds its own misses an interruption.
- A drag handle takes a press anywhere in its box, not only on its dots.
- The first click on a search box types. A popup that opens with a second field to click is a finding.
- ESC closes the topmost plugin layer first: edit mode before the options window.
- Hooks cannot tell mouse buttons apart, so a right click fires `ONCLICK` too. A destructive action needs a second step, such as a menu row.
- A `KeyDown` handler acts only on its own key and leaves game keys alone.

## Options windows

- Controls in a column start and end on the same lines, and a highlight is drawn inside what it marks. Compare what is drawn, since two components of one width can draw to different edges.
- What is chosen and what is being dragged never look alike.

## Tooltips and popups

- Raised above every element by a `MoveToFront` on its first show, never while hidden, since the client stops drawing a component moved to the front while hidden. Kept on screen: flipped below the icon when there is no room above, clamped at the side edges.
- Hidden on leave, and hidden or updated when the hovered slot empties or changes during a tick.
- One popup open at a time. Opening a page or another popup closes the rest, and so does leaving a mode: a confirm opened in edit mode closes with it.
- An open dropdown draws over everything under it. A button, a note or an empty state built after the list covers it, per api-contract.md's stacking rule.

## States

- An empty state says what to do, such as "Use an ability to add it here". A pending state says what is pending, such as "Looking up name".
- A swap alone changes nothing else. With a buff, a debuff and a cooldown running, change the target, the weapon, the ammo and the profile, log out and in, and hide and show the part: nothing flashes, loses its time or changes size.
- Player and target elements hide when their data is gone: logged out, no target, or the source interface unloaded. They never show stale values or zeros.
- Numbers follow the game's formats: commas below 10,000, then K and M, rounded down so they never overstate.
