# city3d: the scheme B city buildings (SEN-C-716)

Generates the whole city's stylized buildings for the map (scheme B of SEN-C-584 §5, owner SEN-Q-1150; palette 乙 of
SEN-C-713, owner SEN-Q-1151) as 150 m chunks the app downloads while the map is tilted (SEN-Q-1154: the existing OSS +
CDN). Report and production steps: `docs/plans/C-716.md`. The app side is `tools/android/overlay/City*.kt`.

```sh
pnpm install                                                    # earcut (once)
node tools/city3d/city3d.mjs all <work dir> [--claimed ids.json] [--bbox W,S,E,N] [--refresh]
node tools/city3d/city3d.mjs update <work dir> --claimed ids.json
node tools/city3d/city3d.mjs sync <work dir> --config sync.json [--dry-run] [--full] [--allow-unclaim]
node tools/city3d/city3d.mjs shared                             # tools/android/overlay/city_models/*.glb
pnpm --filter city3d test
```

- `all` fetches what is missing into `<work>/raw` (the r8 `buildings.geojson` from `modules/dynamic_farm/map/config.json`,
  the City's ArcGIS copies of DataSF footprints with LiDAR heights and the street tree list, OSM parks, roads and
  street lamps), prepares them once into `<work>/prep` (`--refresh` prepares again), builds every chunk into
  `<work>/publish` and remembers the claims and per-chunk sizes in `<work>/state.json`. `--bbox` builds one area only
  (same grid). About 4 minutes and 2.3 GB of memory for the whole city on the mac-mini, fetch included.
- `update` rebuilds only the chunks of parcels whose claim changed since the last run (one chunk per parcel) and
  prints the files to upload, `manifest.json` last. Old chunk files stay: clients still on the old manifest keep
  working.
- `<work>/publish` is what goes to the CDN: `manifest.json` and `c/<i>_<j>.<hash>.bin`.
- `sync` (SEN-C-725, run every 5 minutes by `deploy/city3d-sync.timer` on the host with the OSS profile) takes the
  claims from the game server (`ops.sh city3d-claims`), runs `update` when they changed, uploads the chunks the live
  manifest does not have yet, reads a sample back through the CDN and uploads the manifest last; it alerts when a run
  fails and leaves the live manifest as it was. Config: `sync.example.json`. Steps: `docs/plans/C-725.md`.

| File | What |
| --- | --- |
| `fetch.mjs`, `prepare.mjs` | Inputs and their preparation: C-712's `fetch712.mjs` and `prepare712.mjs` (C-512 / C-550 rules, grid-indexed). |
| `model.mjs` | The C-563 ④ v3 building, roof gear, tree and lamp models in palette 乙 (`palette.mjs`). |
| `city.mjs` | Chunking by parcel, claimed parcels left out, the chunk file and manifest formats, `buildAll` and `update`. |
| `glb.mjs` | The prototypes' GLB writer, unchanged. |
| `sync.mjs` | The timer's run: claims, rebuild, upload, alerts (SEN-C-725). |
| `city3d.mjs` | The command line above. |
