# Cardputer Library

Firmware for the **M5Stack Cardputer ADV**, on one page: **https://brunofernandeso.github.io/cardputer-library/**

Each card on the page offers two files:

- **Download for M5Launcher**: the app image. Copy it to the SD card and install it from [M5Launcher](https://github.com/bmorcelli/Launcher). M5Launcher stays as the home screen.
- **Flash full image**: the merged image, flashed from the browser (desktop Chrome or Edge) with [ESP Web Tools](https://esphome.github.io/esp-web-tools/). It replaces everything on the device, including M5Launcher.

This repository holds only the page, the firmware binaries, screenshots and metadata. The projects' source code lives in their own repositories.

## How it works

```
project repo                              this repo
------------                              ---------
push tag v1.2.0
  └─ .github/workflows/release.yml
       └─ calls build-and-publish.yml ──► .github/workflows/build-and-publish.yml
            1. pio run                         (reusable workflow)
            2. app .bin + merged .bin
            3. GitHub Release in the project repo
            4. scripts/publish.sh ─────────► firmware/<id>/ + projects.json
                                              └─ GitHub Pages serves the page
```

| File | What it is |
| --- | --- |
| `index.html`, `style.css`, `app.js` | The page. Static, no build step. It reads `projects.json`, then each `firmware/<id>/info.json`. |
| `projects.json` | The list of project ids, in display order. |
| `firmware/<id>/` | One project: the two `.bin` files of its latest version, `screenshot.png`, `info.json` (texts, version, sizes) and `manifest.json` (for ESP Web Tools). |
| `scripts/publish.sh` | Writes `firmware/<id>/` and updates `projects.json`. Run by CI, or by hand to seed or repair. |
| `scripts/test.sh` | Self-test for `publish.sh`. |
| `.github/workflows/build-and-publish.yml` | The reusable workflow every project calls. |
| `.github/workflows/test.yml` | Runs `scripts/test.sh` when the scripts change. |
| `templates/` | The two files a project needs: `release.yml` and `library.json`. |

Only the latest version of each project is kept here. Older versions stay in each project's GitHub Releases.

## Adding a project

In the project's repository (a PlatformIO project for the Cardputer):

1. Copy [`templates/release.yml`](templates/release.yml) to `.github/workflows/release.yml`. Change `pio_env` and `flash_size` if the project uses other values.
2. Copy [`templates/library.json`](templates/library.json) to the project root and fill it in:

   | Field | Meaning |
   | --- | --- |
   | `id` | Folder and file name prefix: lower-case letters, digits and dashes. Never change it later. |
   | `name`, `tagline` | Shown on the card. |
   | `description` | Two or three sentences, shown under "Details". |
   | `features` | A list of short lines. |
   | `controls` | A list of `[where, keys]` pairs. Write key names between backticks (`` `Enter` ``); they are drawn as keys. |
   | `screenshot` | Path of a PNG inside the project. Optional: leave the field out if there is none. |

3. Add the `LIBRARY_TOKEN` secret to the project repo. It is a fine-grained personal access token limited to this repository with **Contents: Read and write**:

   ```
   gh secret set LIBRARY_TOKEN -R <owner>/<project>
   ```

   The command asks for the value. Without the secret the release still works; only the library page is not updated.
4. Push a version tag:

   ```
   git tag v1.0.0
   git push origin v1.0.0
   ```

Nothing in this repository needs editing by hand: the workflow adds the project to `projects.json` and writes its folder. The page shows it about a minute after the run finishes.

## A project with several firmware variants

When one project builds different firmwares (for example one per add-on unit), each variant gets its own card:

1. Write one metadata file per variant, each with its own `id` and `name`, for example `library-unit-a.json` and `library-unit-b.json`.
2. In `release.yml`, call the workflow once per variant, passing `pio_env` and `library_json`. Chain the jobs with `needs:` so they run one after the other:

   ```yaml
   jobs:
     unit-a:
       uses: BrunoFernandesO/cardputer-library/.github/workflows/build-and-publish.yml@main
       with:
         pio_env: unit-a
         library_json: library-unit-a.json
       secrets:
         LIBRARY_TOKEN: ${{ secrets.LIBRARY_TOKEN }}
     unit-b:
       needs: unit-a
       uses: BrunoFernandesO/cardputer-library/.github/workflows/build-and-publish.yml@main
       with:
         pio_env: unit-b
         library_json: library-unit-b.json
       secrets:
         LIBRARY_TOKEN: ${{ secrets.LIBRARY_TOKEN }}
   ```

All variants land in the same GitHub Release of the project. To publish a variant by hand, set `LIBRARY_JSON=library-unit-a.json` when running `scripts/publish.sh`.

The workflow always builds into `.pio/build`, even when the project's `platformio.ini` sets another `build_dir`.

## Releasing a new version

Push a new tag (`v1.1.0`, ...) in the project. The workflow replaces the project's `.bin` files here with the new ones.

## Seeding or repairing an entry by hand

`scripts/publish.sh` also runs on a PC, in Git Bash. It needs **jq or Python 3** for the JSON steps: it uses `jq` when it is installed (GitHub's runners have it) and Python otherwise (so nothing extra to install on a PC that already has PlatformIO). Both write identical files.

```
# 1. Get the two .bin files of the release
gh release download v1.0.0 -R <owner>/<project> -D /tmp/out

# 2. Publish them into this checkout (the project checkout supplies library.json and the screenshot)
PUBLISH_DATE=2026-12-09T12:00:00Z scripts/publish.sh ../<project> /tmp/out v1.0.0

# 3. Commit and push
git add -A && git commit -m "Publish <id> v1.0.0" && git push
```

`PUBLISH_DATE` is optional (default: now). Publishing the same version again changes nothing.

## Removing a project

Delete its folder `firmware/<id>/` and its id from `projects.json`, then commit and push. Also remove `.github/workflows/release.yml` from the project, or the next tag publishes it again.

## Testing changes to the script

```
bash scripts/test.sh
```
