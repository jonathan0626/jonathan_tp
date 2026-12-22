<picture>
  <source media="(max-width: 640px)" srcset="./docs/images/cover-mobile.webp">
  <img src="./docs/images/cover.webp" width="100%" alt="Transit Gates for FiveM">
</picture>

<p align="center">
  <a href="#install">Install</a> &nbsp; · &nbsp;
  <a href="#routes">Routes</a> &nbsp; · &nbsp;
  <a href="#zone-access">Zone access</a> &nbsp; · &nbsp;
  <a href="#verify">Verify</a>
</p>

Connect camps, guide new arrivals and manage restricted islands on an ESX server. Walk up to a gate and press **E** to see the destination, travel time and cost before you commit.

<p align="center">
  <picture>
    <source media="(max-width: 640px)" srcset="./docs/images/device-mobile.webp">
    <img src="./docs/images/device.webp" width="540" alt="Instructor device showing three destinations with a five-second travel time">
  </picture>
</p>

## Install

Requires **OneSync** and **ESX Legacy**. The resource uses ESX inventory and job APIs directly. No SQL import or frontend build is needed.

1. [Download the resource](https://github.com/jonathan0626/jonathan_tp/archive/refs/heads/main.zip) and extract it as `resources/[local]/jonathan_tp`. Keep `fxmanifest.lua` directly inside that folder.
2. Adapt [config.lua](./config.lua) to your map. The island coordinates and item keys are examples. Verify the ground, destination headings and zone exits in your map build before enabling travel.
3. Register the items and grades below, or replace them with existing equivalents. Start the resource after ESX.

```cfg
ensure es_extended
ensure jonathan_tp
```

**Upgrading from v1?** Replace the old resource files together and transfer your zone names, pass keys and exempt jobs into the new configuration. The old client-supplied teleport events have been retired. Custom jobs that bypass the island job check now live in `Config.AllowedJobs`.

**Updating an existing installation?** Restart the full resource with the client, server and NUI from the same revision. The server now waits for a departure confirmation from the client. Older clients time out before moving. Existing v2 route settings still work.

## Routes

| Entry | Default behavior |
| --- | --- |
| Starter island | One-way departure to the main camp (60%) or city camp (40%). Requires `unemployed` grade 0 and a balance of 3,000 `money`. The balance is retained. Arrival changes the grade to 1. |
| Camp gates | Travel in either direction. Each completed crossing costs 10 `transport_item`. |
| Instructor device | Use `newbie_transport` to pick the island or either camp. The five-second trip leaves the device in your inventory. |

The starter route requires **both grades** to exist. The server checks the `money` inventory entry first and uses the ESX cash balance when that entry is absent. Change the weights in `to.locations` with positive integers. The server makes the draw.

Use <kbd>↑</kbd> and <kbd>↓</kbd> to select a destination and **確認傳送** to start the countdown. Stay on foot and within the gate radius until departure.

- **準備出發** · Press <kbd>Esc</kbd> or select **取消傳送** to cancel without spending a fare.
- **載入目的地** · The crossing has started. The cancel button disappears and movement pauses while the map loads.

<details>
<summary>Preview the starter gate and its requirements</summary>
<p align="center"><img src="./docs/images/gate.webp" width="510" alt="One-way departure with 60/40 camp odds and a non-consuming balance check"></p>
</details>

## Zone access

The server gives unauthorized players five seconds to leave. Stepping outside or regaining access clears the warning. Each zone has its own exit.

- **Starter island** accepts the configured job and exact grade, an exempt job, or the instructor device.
- **Private islands** accept either a pass or its invitation. Replace `island_a`, `island_b`, `island_c` and the corresponding `_invite` keys. Using a pass places a waypoint without consuming it.
- **Instructors** can open a read-only roster for the zone selected by `rosterZone`. Remove that field to hide the roster.
- **Admins** use `/zonemenu` to inspect zones or move a player to the configured exit. Lists are limited to the caller's routing bucket. Removal requires confirmation and a fresh server-side location check.

<details>
<summary>Preview the administrator panel</summary>
<p align="center"><img src="./docs/images/zones.webp" width="510" alt="Zone selector and player roster with individual removal controls"></p>
</details>

## How a trip works

1. [The client](./client.lua) detects the nearest gate, displays its terms and submits the route index and direction or device selection.
2. [Access rules](./server/access.lua) resolve the destination, cost and job from server configuration. [The server](./server.lua) checks the character, bucket, proximity and inventory before and after the countdown.
3. The server waits for the full countdown and a matching trip confirmation. If no confirmation arrives within two more seconds, the player stays at the gate.
4. After moving the character, the server allows four seconds for the client to report loaded collision at the destination. OneSync must independently place the character within four metres. The server rechecks access before charging the fare or changing the job.

A failed crossing attempts to restore the original position and heading only for the same character, ped and routing bucket. A lost reply releases the controls after a timeout. Check your location and balance before trying again. The interface never retries a paid request automatically.

## Verify

Run the default configuration with Lua 5.4 and Node.js 20 or newer.

```sh
lua5.4 tests/run.lua
node --test tests/nui.test.cjs
```

The tests simulate the game and inventory APIs. They cover cancellation, delayed map loading, stale replies, disconnects and resource stops. On a staging server, cancel a trip, try both directions and verify that only completed crossings spend ten units each. Check slow-streaming map areas, then test restricted zones and the instructor and admin views with separate characters.

<p align="center">
  <a href="https://github.com/jonathan0626#fivem-scripts"><picture><source media="(max-width: 720px)" srcset="./docs/images/j-tech/all-mobile.svg"><img width="100%" src="./docs/images/j-tech/all.svg" alt="J-Tech Scripts — All 12 FiveM scripts"></picture></a><br>
  <a href="https://github.com/jonathan0626/jonathan_blips"><picture><source media="(max-width: 720px)" srcset="./docs/images/j-tech/blips-mobile.svg"><img width="33.33%" src="./docs/images/j-tech/blips.svg" alt="Map Blips — GPS waypoints"></picture></a><a href="https://github.com/jonathan0626/jonathan_squad"><picture><source media="(max-width: 720px)" srcset="./docs/images/j-tech/squad-mobile.svg"><img width="33.33%" src="./docs/images/j-tech/squad.svg" alt="Squad HQ — Teams and rankings"></picture></a><a href="https://github.com/jonathan0626/jonathan_bike"><picture><source media="(max-width: 720px)" srcset="./docs/images/j-tech/bike-mobile.svg"><img width="33.33%" src="./docs/images/j-tech/bike.svg" alt="Portable Bikes — Vehicle durability"></picture></a>
</p>
