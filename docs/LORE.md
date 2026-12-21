# IceRise — world and lore

IceRise is an original setting. This file is the reference for names and story used
in-game (menu text, NPC dialogue, event text, item flavour).

## The Rise

Ninety years ago the climate-control network known as the **Veil** failed. The Veil was
a chain of orbital mirrors and ground heat-pumps that had kept a warming world
comfortable for two centuries. When its control lattice crashed, the mirrors drifted,
the heat-pumps ran backwards, and the ice came back in one generation instead of ten
thousand years. People call it **the Rise**: the season the glaciers stood up and walked.

Most of the northern continent now lies under kilometre-thick ice sheets. Life clings
to the **basins**: valleys where old Veil heat-pumps still leak warmth from deep vents,
keeping the ground thawed, green and contested.

## The Greenmelt

The game takes place in **the Greenmelt**, a wide basin where a cluster of buried
heat-pumps woke up again. The ice pulled back over a few years, exposing forest, rock
and the rusted shells of pre-Rise towns. Whoever controls the Greenmelt controls food,
water and the thing everyone wants most: **heatcore**.

**Heatcore** is the dense thermal ceramic at the heart of each Veil heat-pump. A single
core can warm a settlement for a winter, power a jet rig, or be broken down into parts
for weapons and armour. Salvaging it is dangerous and very profitable.

### Regions

The Greenmelt is about 3 km across, ringed by frozen mountains. Danger rises the further
you go from the basin (code: `game/world/Zones.gd`):

| Region | Where | Recommended level |
|---|---|---|
| Greenmelt Basin | the warm centre, around Kettle Outpost | 1-6 |
| Thornridge Wilds | east | 5-12 |
| Saltmere Fens | south, wet lowlands | 8-15 |
| Hollow Pine Weald | west, deep forest | 11-18 |
| Frostfang Reach | north, where the snow line drops | 14-21 |
| Emberfall Barrens | the far south-east, scorched by burst heat-pumps | 18-25 |
| Rimeward Wastes | the frozen far north-west | 23-30 |

### Settlements

People came back with the heat. Each region has its villages and a town; the four wilds
each have a walled city (**Thornwick**, **Saltmere**, **Pinehollow**, **Fangmoor**), and two
capitals hold the Greenmelt together: **Kettlehold**, seat of the basin, and **Rimegate**,
the fortress at the edge of the wastes. Raiders and wolves keep their distance from
settlements (code: `game/world/Settlements.gd`, models in `tools/blender/buildings.py`).

## Rimrunners

Players are **Rimrunners**: freelance salvagers who work the edge between ice and thaw.
They wear **rigs**, powered exoframes with a short-burst jetpack, built by whichever
workshop could afford to make them:

- **Bulwark**: a heavy rig built to hold ground for settlers under attack.
- **Skirmisher**: a light, fast scouting rig made for crossing crevasse fields.
- **Marksman**: a long-range rig with a grapple line, first built to cull ice-wolves.
- **Fieldwright**: an engineer's rig that deploys turrets and mending beacons.

Rimrunners are paid by contract, keep what they salvage, and answer to nobody.

A Rimrunner who logs enough field hours in one rig gets it rebuilt for a specialty. The
workshops call these **specializations**; each keeps the rig's first tool and swaps the rest:

- Skirmisher -> **Vaultrunner** (never stops moving, hits the same target harder and harder)
  or **Emberwing** (a heatcore burner that sets groups of raiders alight).
- Bulwark -> **Glacier** (a walking ice shelf that soaks everything) or **Ram** (charges the
  line and finishes what's left up close).
- Marksman -> **Longwatch** (patient crit sniper) or **Stormline** (shock rounds that arc from
  raider to raider).
- Fieldwright -> **Warden** (walls and twin turrets) or **Sparkwright** (shock lance and a
  shared shield grid).

A specialized rig takes **tuning**: small workshop tweaks (perks) bought with the trust a
Rimrunner earns in it. Past the last rebuild, long service is marked in **Rime Ranks**, and
each rank earns a favour from the Kettle: a cache, a crate of parts, heatcore, or a little
more power in every rig.

Rigs can only be swapped at a rack: Kettle Outpost, the drop zone, or a cleared camp's fire,
and never mid-fight.

## Kettle Outpost

**Kettle Outpost** is the Rimrunners' base in the Greenmelt: a ring of crates, a
workbench and a heated canopy built over a vent the locals call the Kettle. It is
neutral ground; nobody fires a weapon under the canopy.

The **Quartermaster**, Ilse Varga, runs the Kettle. She was a heat-pump technician before
the Rise and is the only one who still remembers how the old machines were meant to
work. She posts contracts, sells gear, and buys anything that might keep the Kettle warm.

## The Raiders

The **Raiders** are scavenger bands who lost their own basins to the ice and came down
into the Greenmelt with nothing left to lose. They camp around campfires near salvage
sites and attack anyone who gets close to "their" heatcore. A band is led by a **Raider
Captain**, usually the toughest survivor wearing the best stolen armour.

## Ice-wolves

The cold brought the wolves down with it. **Ice-wolves** are big, pale and fast, and they
hunt the Greenmelt in packs of three or four from dens ringed with boulders and old
bones. They carry no weapons and drop little salvage, but they will run down a Rimrunner
who strays too far from cover. Larger packs follow a **Pack Alpha**, a scarred grey brute
with ember-coloured eyes; alphas have a habit of swallowing loose heatcore. Ilse pays for
culls. Drive a pack off and it will be back at its den within a couple of minutes.

## Makers

Gear in the Greenmelt comes from four workshops that survived the Rise:

- **Halvard Works**: heavy plating and cores from a shipyard town now locked in sea ice.
- **Kestrel Dynamics**: thrusters and light frames, ex-aircraft engineers.
- **Ostrava Arms**: rugged firearms built to fire in deep cold.
- **Lumen Systems**: modules and electronics, the last of the Veil's own suppliers.

## Events

- **Supply Drop**: Kettle Outpost air-drops a cargo pod of heatcore to Rimrunners in
  the field. The pod's cold-lock takes time to thaw open, and the Raiders hear it land.
- **Bounty: Raider Captain**: a captain has grown bold enough to raid the Kettle's
  supply lines. The Quartermaster pays for proof they've fallen.
- **Hold the Relay**: old Veil relay masts still stand in the Greenmelt. Charge one by
  standing close and it sends a burst of weather data back to the Kettle, buying the
  basin a few more warm days. Raiders tear the masts down for scrap.
- **Downed Sled**: a Kettle supply sled has gone over in a drift. Its crates are scattered
  in snow deep enough to wade through, and the wind will bury them within minutes.
- **Raider Drop**: raider bands bought old cargo beacons from the coast. Planted in the
  snow, a beacon guides drop-sleds of raiders straight to it until somebody breaks it.
- **Camp Siege**: a settler family has camped around a stolen heater. Raiders want it,
  and the wolves follow the raiders. Keep the heater running until they give up.
- **Whiteout Anomaly**: where a Veil mirror's beam still lands, the cold knots itself
  into a spinning core of ice ringed by shards. Its gusts knock a Rimrunner flat. Break
  the shards, then the core, and the storm falls apart.

## The Rimewyrm

Something lives under the deepest meltwater lake. The Kettle's old hands call it the
**Rimewyrm**: a long armoured neck plated with frost, rising out of the water every so
often to feed on the heat the Rimrunners carry. It breathes rings of killing cold, and its
tail slams the shore hard enough to knock a Rimrunner flat (jump it). Hurt it badly and
it slips back under, sending ice-wolves and raiders who follow it for scraps up onto the
shore, then rises again. It takes a crowd to bring down. Whoever fought it shares what it
leaves on the shore. The Kettle sounds a warning a minute and a half before it surfaces.

## The Sunk Reactor

Before the Rise, the Veil ran its pump stations off small heat reactors. One sank into the
permafrost not far from the Kettle when the ground under it thawed and refroze. The Kettle has
a hatch down to it (**the Reactor Gate**, beside the outpost) and sends parties of up to
five Rimrunners at a time. A run means lighting the station's old heater and keeping it
running while raiders pour in through the wall gates, breaking the three **siphons** that
scavengers bolted on to bleed it dry, then holding the lift pad until it rises, with the
station's **Warden** (a raider boss who has made the place his own) trying to stop you.
The lift brings the party home with a share of the station's stores each.

## The bounty board

A board beside Ilse's canopy lists the Kettle's standing requests: five **daily**
bounties that change every day and three **weekly** ones, one of which is always the
Rimewyrm and one the Sunk Reactor. Claim them at the board for cash, parts, XP and now and
then heatcore or a catalyst.

## Drill rigs

A **drill rig** is a portable derrick that taps the heat under the ice. It only bites on
hot ground near a heat vent. The noise and glow carry for kilometres, so raiders and
ice-wolves come for the rig itself. Whoever guards it until the tank is full splits the
yield: heatcore, cash, parts and now and then a shard. A large rig drills longer, draws
bigger waves and pays double. Ilse sells the kits, and supply drops and sieges sometimes
leave one behind.

## Getting around

- **The Kettle shuttle** is an open-deck hauler that loops between Kettle Outpost and three
  waystations: Thornridge, Saltmere and Hollow Pine. It flies high over the ridgelines.
  Rimrunners ride the deck and step off wherever they like.
- **Wings.** Every jet rig has fold-out wings. They glide well but stall if you get greedy
  and point the nose up.
- **Glider pads** are compressed-air launchers. A permanent one stands at every stop, and
  Ilse sells fold-up pads that hold their charge for about ten minutes.
- **Snow bikes and crawlers** are kept at the stops for anyone to use. A crawler carries a
  driver and three riders who can shoot from the back.
- **Meltwater** in the Greenmelt never freezes, but it is barely above freezing. Wade in
  past your waist and the cold drains your rig's shield, then you.

## Heat vents

Wrecked Veil heat-pumps dot the Greenmelt. Their housings split open long ago, and the
heatcore inside still glows. A Rimrunner can tap a vent for raw heatcore (hold E); the
vent then needs about ten minutes to build up again. Vents further from the Kettle hold
more. Raider Captains carry heatcore too, and a cleared camp always leaves a little behind.

Ilse burns heatcore into gear at the Kettle workbench (**infusion**): each infusion raises
an item one rarity grade, strengthening its stats and sometimes adding a new one.

## Heatcore shards

Heatcore that cools too fast splinters into **shards**: thumbnail crystals that still hold
a charge. Rimrunners sort them by colour. **Frost** shards run cold and sharp, **ember**
shards run hot and full, **gale** shards hum and carry far. Set into a gun's housing or a
rig's ability harness, they push it in their direction. Ilse fuses three of a kind into a
stronger one (seven grades in all), or two colours into a **hybrid** that does some of both.

The Kettle bench takes kit to **+7**. Every so often the metal takes a **frostmark** as it
cools, a pale crackle along the seam, and jumps two grades for the price of one. Ilse sells
catalysts that make it more likely.

## Damage and kit

The Greenmelt hurts in five ways: **kinetic** (bullets, claws), **heat** (heatcore fire),
**shock** (Veil-era arc tech), **frost** (the cold itself, and anything that lives in it) and
**toxin** (the sludge that leaks from broken pumps). Ice-wolves bite with frost and laugh it
off, but heat drives them back. Bold captains load heat rounds. A **helm** turns one kind
aside; a **medkit** patches you up; a **trinket** is a scavenged charm wired to the rig that
kicks in on a kill, a crit or a bad moment.

## Online worlds

Each online world is a separate copy of the Greenmelt, named **IceRise world N** in the
lobby list. Rimrunners who join the same world share its camps, events and Raiders.
