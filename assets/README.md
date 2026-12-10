# Map data and art

- `theater.json` contains a reduced navigation grid from the latest World of War map, the source archive SHA-256, and converted world coordinates. Each cell covers 256 original world units.
- `theater.png` is an original color render of the pathing grid and terrain heights. The render uses geometric map data and procedural colors.
- The Ace, Rifle, Engineer, Core and Foundry portraits are converted BLP images from the procedural Mobile Suit art in the first World of War Mobile Suit map revision. They use the rendered designs for Vesper, Carbine, Mechanic, Command and Fabricator from that revision.

The standalone project embeds the extracted and converted assets. It has no game-data installation or Warcraft engine dependency.

`roster.json` includes the nine faction rosters based on the map's custom unit objects, original production buttons, role assignments, and hero entries. Unit names, training prerequisites, attack targeting, costs, tech relationships and faction roles are consumed by the skirmish.
