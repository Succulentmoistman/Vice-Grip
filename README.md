# Vice Grip

**Grab anything. Hang on. Climb it.**

![Vice Grip](screenshots/cover.jpg)

Vice Grip is a story mode mod for GTA VI on PC. It lets you grab cars, planes, walls and ledges with either hand and hold on with real ragdoll physics. There are no canned animations: your body swings, drags and dangles from the exact spot you grabbed.

## Features

- Grab with each hand separately
- Hang from moving vehicles and keep your momentum when you let go
- Climb hand over hand and pull yourself over ledges
- Hands open when reaching and close when gripping
- Stamina, with an unlimited option
- In-game menu with sounds and remappable grab buttons
- Controller and keyboard support

| | |
|---|---|
| ![Hanging from a crane](screenshots/crane.jpg) | ![Dragged behind a van](screenshots/van.jpg) |
| ![Hanging from a helicopter](screenshots/helicopter.jpg) | ![Climbing a wall](screenshots/climbing.jpg) |

## Requirements

- GTA VI on PC, story mode
- [VISE](https://github.com/letilav0/VISE), which runs the script

## Installation

1. Download `ViceGrip.zip` from the **Releases** section of this page and open it.
2. Copy `ViceGrip.luau` **and** the `vice_grip` folder into VISE's `scripts` folder. It should look like this:

   ```
   scripts/
   ├── ViceGrip.luau
   └── vice_grip/
       ├── panel.png
       ├── title.png
       └── ...
   ```

3. Start the game and stand on flat, open ground, away from walls and cars.
4. Press **HOME** and wait for "All set". This takes up to a minute. Your character lies down and twitches while the mod finds the hands and chest.

## Controls

| Action | Controller | Keyboard |
|---|---|---|
| Grab, left hand | Square + L2 | E |
| Grab, right hand | Square + R2 | R |
| Let go | Release the trigger | Release the key |
| Move or pull the left arm | Left stick | WASD |
| Move or pull the right arm | Right stick | Arrow keys |
| Climb over a ledge | Keep pulling up | Keep pulling up |
| Right stick: arm or camera | R3 | - |
| Open the menu | Square + D-pad up | F1 |

Square is only needed for the first grab. The grab buttons can be changed in the menu.

## Menu

![The menu](screenshots/menu.jpg)

| Switch | What it does |
|---|---|
| Grabbing | Turns the whole mod on or off |
| Climbing | Arm control, pull-ups and climbing over ledges |
| Unlimited stamina | Hold on for as long as you like |
| Keep weapon away | Grabbing never draws or fires a weapon |
| Mute pain sounds | No groaning while you hang |
| Menu sounds | The sounds of this menu |

## How it works

The whole mod is one readable Luau script, `ViceGrip.luau`. The body becomes a loose ragdoll, the hand is fixed to the surface with one of the game's own physics joints, and the arm pulls the chest toward the grip. If a joint cannot be used, a force holds the hand in place instead. The settings at the top of the script are commented, so you can adjust them.

The `vice_grip` folder holds the menu's pictures and sounds. There is nothing to compile.

## Troubleshooting

- **Hanging looks wrong:** press HOME again on flat, open ground.
- **The setup fails:** turn off No Ragdoll in the VISE menu and try again.
- **No artwork or sounds:** put the `vice_grip` folder right next to `ViceGrip.luau`, not inside another folder.
- **Something else:** open an issue and attach your `vise.log`.

## Credits

See [CREDITS.md](CREDITS.md).

Created by **succulentmoistman**.
