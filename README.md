# Civetta Tempesta RW1

A fictional Le Mans Hypercar prototype for BeamNG.drive: 5.0 V10, 200 kW hybrid front axle and a full race car cockpit. Built by Raceware.

**This is a work-in-progress alpha.** It drives, it crashes, and it still has bugs.

Full guide with pictures: https://www.raceware.dev/tempesta-rw1

## Versions of the car

| Version | Power | Notes |
|---|---|---|
| Race | 500 kW (680 PS) | Bare carbon |
| Civetta Works #9 | 500 kW (680 PS) | Factory car, red and carbon |
| Oilex Racing #27 | 500 kW (680 PS) | Four blues |
| Blastr Energy #77 | 500 kW (680 PS) | Yellow, orange and purple |
| Raceware Racing #10 | 500 kW (680 PS) | Acid yellow and carbon |
| Unlimited #9 | 835 kW (1,135 PS) | No rulebook: V10 without its power cap, front motor from a standstill, +50% downforce, prototype camouflage |

The Unlimited uses the same engine, front motor and battery as the race car, with the limits removed.

## Install

1. Close BeamNG.drive.
2. Download `civetta_tempesta_rw1.zip` from the [Releases page](https://github.com/xapraillet-pixel/Civetta-Tempesta-RW1/releases/latest). **Do not extract it.**
3. Press **Windows + R**, paste this path and press Enter:

   ```
   %LOCALAPPDATA%\BeamNG\BeamNG.drive\current\mods
   ```

4. Copy the ZIP file into that `mods` folder, not into `unpacked`.
5. Start the game and pick **RW1 Hypercar LMH** (brand: Raceware) in the vehicle selector.

**To update:** replace the old ZIP file. If you installed an older version in `mods\unpacked`, delete its `rw1_raceware` folder first.

**To remove the mod:** delete the ZIP file.

The green **Code > Download ZIP** button gives you the source files. The game cannot load that ZIP as it is.

### It does not work?

- **The car is not in the list:** the files are one folder too deep, or you used the ZIP from the Code button. Use the one from the Releases page.
- **"Main slot not found", or the car does not load:** the game cannot see part of the files. Close the game, delete every copy of the mod and install the ZIP again.
- **The car pulls to one side with a controller:** turn off steering mods such as Advanced Steering.

## What is new in v84

- Electric pit exit with full front motor torque, and the V10 restarts sooner.
- The nose no longer comes off whole in a 50 km/h wall hit. It stays on and crumples. The rear floor holds better too.
- Cameras point straight ahead, and the car spawns straight.
- One ZIP file to install.

These changes were checked in simulation, not in the game yet.

## First start

- Press **V** to start the car and **V** again to stop it.
- All the other keys are in **Options > Controls**, once the car is spawned.

## Known issues

- The JBeam still needs a lot of work, so expect strange crash damage.
- The car has about 300,000 triangles and heavy textures. Weak PCs may struggle.
- The paint colours have no effect. Pick a livery instead, in the vehicle selector or in the parts menu (Paint Design).
- The new Unlimited power figures have not been driven in game yet.
- The V10 still uses the Scintilla sounds.

## Found a bug?

Say what you were doing, and add a screenshot and your `beamng.log` file.

## Licence and credits

Free mod by Raceware by Digiturn, under CC BY-NC-SA 4.0: share it and modify it with credit, but do not sell it. See [LICENSE.txt](LICENSE.txt).

The engine block, cylinder heads, part of the intake, part of the JBeam and the V10 sounds come from the Civetta Scintilla. The Civetta, Oilex, Blastr and other sponsor names and logos come from the game too. All of this belongs to BeamNG GmbH and is not covered by this licence.
