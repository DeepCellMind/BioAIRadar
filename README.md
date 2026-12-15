# BioAI Radar

A Mac app and an iPhone/iPad companion app that track **what AI can and can't yet do in bioinformatics**. They refresh every day and sync through iCloud.

```
GitHub repo (feed/feed.json)  ◀── daily GitHub Action: bioRxiv + arXiv + PubMed + tool releases
        │                                              + optional Claude review of statuses
        ▼  (downloaded by both apps)
 Mac app  ◀──── iCloud (CloudKit + key-value store) ────▶  iPhone app
 bookmarks, notes, read marks, feed address, "last seen"
```

## What's in the app

| Tab | Shows |
|---|---|
| **Today** | Daily summary, status changes from the last 14 days, and new papers and releases grouped by day. Unread items have a dot. |
| **Can & Can't** | Three lists: *AI can do this now*, *Just becoming possible*, *Not yet done*. |
| **Capability Map** | Six areas (structure, design, genomics, single-cell, agents, clinic). You can filter by status and search. |
| **Tools** | Key models and software, with their latest GitHub release. |
| **Saved** | Bookmarks and per-capability notes, synced through iCloud. |

Status levels: **Routine** → **Works** → **Emerging** → **Not yet**. Each capability has dated evidence links and a status history.

The app ships with a researched seed feed (Dec 14, 2026), so it works before you set anything up.

## 1. Build the apps (about 10 minutes)

Requirements: Xcode 16 or later, macOS 14 or later, and a paid Apple Developer account (CloudKit needs one).

```bash
brew install xcodegen
cd BioAIRadar
# Bundle ID: com.deepcellmind.BioAIRadar · iCloud container: iCloud.com.deepcellmind.BioAIRadar
xcodegen
open BioAIRadar.xcodeproj
```

In Xcode, select the **BioAIRadar** target, then **Signing & Capabilities**:
1. Set **Team** to your account.
2. Under **iCloud**, check that **CloudKit** and **Key-value storage** are ticked. Then tick the container `iCloud.com.deepcellmind.BioAIRadar`, or press **+** to create it. Xcode registers it with Apple.
3. Run the app on **My Mac**, then on your iPhone (pick it as the run destination). Use the same Apple ID on both devices.

To check that sync works, bookmark something on the Mac and it should appear on the phone within about a minute. The first sync can take longer.

Without XcodeGen: create a new **Multiplatform App** called BioAIRadar in Xcode. Delete its generated Swift files, drag in the `App` folder, and add these capabilities: iCloud (CloudKit + Key-value storage), Push Notifications, and Background Modes (Background fetch, Remote notifications). Then add `BGTaskSchedulerPermittedIdentifiers = [bioairadar.refresh]` to Info.

## 2. Publish the daily feed (about 5 minutes)

1. Create a **public** GitHub repo and push this folder to it. The repo is public so the apps can download the feed without signing in.
2. Optional but recommended: in **Settings → Secrets and variables → Actions**, add the secret `ANTHROPIC_API_KEY`. This lets Claude review each day's papers, write the summary, and move capabilities between statuses. Without it, the updater still collects new items but leaves statuses unchanged. To choose a different model, add a repository variable `ANTHROPIC_MODEL`.
3. In **Actions**, open *Daily feed update* and click **Run workflow** once to test it. After that it runs every day at 05:17 UTC.
4. The app already points at `https://raw.githubusercontent.com/DeepCellMind/BioAIRadar/main/feed/feed.json` (the repo must be public). To use a different address, open **Settings** (⌘, on the Mac, or the gear icon on iPhone) and paste
   `https://raw.githubusercontent.com/<you>/<repo>/main/feed/feed.json`.
   The address syncs to your other devices through iCloud.

The iPhone checks for updates in the background a few times a day. The Mac checks at launch and every 3 hours while open, and you can press ⌘R to check now. Turn on **Notify me** in Settings to get an alert when a new update arrives.

## How the updater decides "can / can't"

`updater/update_feed.py` (standard library only):
1. Collects AI-related items from the last 2 days: bioRxiv (bioinformatics, genomics and related categories), arXiv q-bio, PubMed, and GitHub releases for each tool that has a `github` field in the feed.
2. Ranks them and removes duplicates. It sends at most 40 to Claude, together with the current capability map.
3. Claude returns a JSON plan: digest picks, status changes with reasons, and new capabilities. The script checks it before applying anything. Evidence links can only come from items it actually collected, so invented URLs can't get in.
4. It writes `feed/feed.json`, and the workflow commits the file only if it changed.

To test locally without the network:
`python3 updater/update_feed.py --feed feed/feed.json --candidates sample.json --plan plan.json --dry-run`

To track a new tool, add it to `tools` in `feed/feed.json` with `"github": "owner/repo"`.

## Feed format (`feed/feed.json`)

- `summary`, `generatedAt`
- `areas[] → capabilities[]`: `id`, `title`, `status` (routine | works | emerging | notYet), `detail`, `tools[]`, `lastChanged`, `evidence[] {title,url,date}`
- `tools[]`: `id`, `name`, `org`, `category`, `access`, `url`, `github`, `lastRelease`
- `digest[]`: `id`, `date`, `kind` (paper | release | news | benchmark), `title`, `summary`, `url`, `source`, `areaIds[]`, `capabilityIds[]`
- `changes[]`: `date`, `capabilityId`, `title`, `from`, `to`, `reason`

## Files

```
App/                      SwiftUI app (one target for iOS + macOS)
  BioAIRadarApp.swift     app entry, background refresh, Mac timer and menu
  Model/                  feed types (Codable) + SwiftData models synced with CloudKit
  Services/               FeedStore (download/cache), AppSettings (iCloud KVS), RefreshScheduler
  Views/                  Today, Can & Can't, Capability Map, Tools, Saved, Settings
  Resources/seed-feed.json
feed/feed.json            the live feed the apps download
updater/update_feed.py    daily updater
.github/workflows/daily-update.yml
project.yml               XcodeGen spec
```
