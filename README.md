# World of War RTS

World of War RTS is an offline Android skirmish prototype based on the World of War custom map. It runs in Godot. An Android player needs only the APK.

## Play

- Tap a unit to select it, or tap **Select army** for the whole force.
- Select **Attack-move** or **Move**, then tap the battlefield. Drag the battlefield or tap the minimap to change the camera.
- Engineers shuttle gold between mines and a command core. Train troops at a foundry and place new buildings near an engineer.
- Fight the Fountain of Trials waves for gold and Ace XP. Bring the Ace to the War Forge to buy gear.
- Find the Iron Vault at the red minimap marker. Defeat its four golems, then the Sovereign. The Divine Rapier returns to the vault after two minutes on the ground.
- Destroy the opposing side's structures. A losing computer player can evacuate engineers and establish one replacement base.

## Port scope

The Android build is a two-side, single-player skirmish with one unit roster. Coastlines, cliffs, starting sites, mine locations, encounter locations and mine capacity come from the World of War map. The unit and building portraits were extracted from the original procedural Mobile Suit art in an earlier revision of the same map. The terrain artwork was rasterized from the map's geometry and pathing. See [asset notes](assets/README.md).

The skirmish ports gathering, construction, attack-move, the fountain, the forge, the vault, the Rapier lifecycle and AI retreat. The original nine-faction roster, hero kits, Warcraft model animations and multiplayer are outside this build.

## Build

Open `project.godot` in Godot 4.7.2. The repository includes an arm64 Android export preset. Install the matching Godot Android export template and Android SDK build tools, then configure the Android SDK and Java paths in Godot.

```sh
godot --headless --editor --import --quit
godot --headless --script res://tests/skirmish.gd
godot --headless --export-debug Android /absolute/path/World-of-War-RTS-debug.apk
```

The [Android workflow](https://github.com/zukito1411/world-of-war-rts/actions/workflows/android.yml) runs the skirmish checks and produces a signed debug APK as a build artifact. The debug certificate is for direct installation and testing.
