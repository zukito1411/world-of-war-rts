# World of War RTS

Play an offline Android skirmish with any of the nine World of War factions. Choose a faction, starting hero, opponent, and difficulty on the setup screen. The mobile build uses the map's roster data and geography in a standalone 2D Godot simulation.

## Factions

Tideborne Naga, Nerubian Brood, Furbolg Clans, Human, Orc, Undead, Night Elf, Shadow Hunters, and Mobile Suit Corps. The roster screen includes workers, recruits, heroes, structures, and building upgrades. Units use their faction's training facilities and requirements.

## Play

- Select an army or tap a unit. Tap terrain to order it to move or attack-move. Drag the battlefield or use the minimap to pan.
- Use **Roster & tech** for faction-specific troops, hero recruitment, buildings and upgrades. Workers can gather gold or wood. Some units fly, support friendly units, or specialize in siege or anti-air.
- **Hero skills** exposes each hero's palette. The Godot implementation uses adapted skill effects and cooldowns for the 2D skirmish.
- The Fountain of Trials supplies encounter XP. Bring a hero to the War Forge to buy gear. At the red minimap marker, kill the four golems and the Sovereign to claim Divine Rapier.
- Destroy the opposing structures. Insane AI grows its economy, scouts for exposed structures, recruits counters, reinforces ongoing sieges, defends threats, and can evacuate workers once.

## Build and test

Open `project.godot` in Godot 4.7.2. The project targets ARM64 Android and runs without a Warcraft III installation.

```sh
godot --headless --editor --import --quit
godot --headless --script res://tests/skirmish.gd
godot --headless --export-debug Android /absolute/path/World-of-War-RTS-debug.apk
```

Use the matching Godot template and configure the Android SDK and Java paths in Godot. The original 3D unit animations and multiplayer are outside this skirmish build. [Asset notes](assets/README.md)

## Automated signed APK releases

Every push to `main` starts the Android workflow. The workflow runs tests, builds the APK, verifies the pinned signing certificate, and publishes a GitHub Release with a unique increasing Android version code. It retains the newest five automated Android releases. Releases outside that managed set are preserved.

Set up signing once from an authenticated GitHub CLI session. Use the existing World of War keystore when preserving installed-app upgrades. The setup command stores the keystore and passwords in GitHub Actions secrets, pins its SHA-256 certificate, and starts the workflow.

```sh
bash tools/setup_release_signing.sh /secure/path/world-of-war.p12
```

For a first permanent release key, generate a dedicated keystore and keep an encrypted backup.

```sh
bash tools/setup_release_signing.sh --create /secure/path/world-of-war.p12
```

The workflow runs verification without publishing until the signing setup is present. After setup, every published APK uses the pinned certificate. [Android workflow](https://github.com/zukito1411/world-of-war-rts/actions/workflows/android.yml)
