# Jharokha

[iPhone setup](ios/README.md)

Jharokha includes a local photo search and album web app for Apple Silicon Macs and a standalone SwiftUI companion for iPhone. Photos, model weights, face vectors and personal settings stay outside the repository.

Open a search result or choose **Choose frames** in an album. Pick Living Room, Bedroom, Both or None. Pass keeps the previous choice. Review the local queues in **Frames**. The Mac does not transmit photos or sync choices to iPhone. Use the iPhone app for the sharing options described below.

## Run on a fresh Mac

Use macOS 15 or newer with Xcode Command Line Tools, Git and uv. From this checkout run the following commands.

```sh
uv sync --locked
git config core.hooksPath hooks
uv run jharokha setup
uv run jharokha review
```

The first launch uses illustrations. For local search, stop the preview and run `uv run python -m jharokha.install_search` only after approving the roughly 10.5 GB model download. Then import a collection using a launcher below. The installer checks pinned file digests. Review the upstream model licenses before using them outside this personal project.

## Reopen on this Mac

Double-click **Open Jharokha.command** on this Mac. Keep Terminal open while reviewing. Control-C stops the server. Reopen the launcher for a new owner session. The server listens only on 127.0.0.1 port 8737.

## Find a private album

1. Choose your profile. In **People**, click your face, choose **This is me**, then **Save person**. Name others and add relationships such as wife, partner or mother. Names are shared in the collection. Relationships are specific to each profile.
2. Check the face examples. Expand **Check all faces** to uncheck incorrect matches. Give two groups the same name to combine them for search. Use distinct names for different people.
3. Open **Search** and ask for “20 photos where I look calm”, “12 photos of me and my wife”, or “15 outdoor portraits from spring 2024”. Change the prompt or refine a draft with “smiling” or “only 10”. Select **Closer look with Qwen** for slower local scoring of up to 36 finalists.
4. Click a result to enlarge it and use the arrow keys. Remove mismatches with × and choose **Save album** to keep a private local draft. These drafts never publish, grant room access or override a Never label.
5. **Lightbox** still supports 1, 2 and 3 for room labels, K and X for keepers, Space to skip and U to undo. Room albums use only explicitly labeled images.

Search uses the requested count (default 20), intersections of known people and a single month, season, year or ISO capture date. Seasons follow Northern Hemisphere calendar months. Winter begins in December of the named year. Undated photos stay out of dated results. Visual phrases rank candidates by similarity, quality and variety. Results can include weak matches, and a smaller pool returns fewer photos. Review expressions yourself. The search cannot determine feelings.

The active collection lives under ~/JharokhaPreview in a private directory. Its local database stores owner-entered names, relationships, album titles and decisions. Face and photo vectors never leave this Mac. Profiles are an attribution choice, not independent logins. The $0 cloud lock remains in force.

## Import a personal sample

Double-click **Sample Apple Photos.command** for the system library or **Sample Takeout.command** for an extracted Google Photos archive. The first run may prompt for macOS Photos permission. PhotoKit names the required library-reading access level “read/write”. This helper never requests a change to your library. It excludes hidden assets and disables iCloud retrieval. If the preview is already running, restart it after sampling. A new sample gets a new private directory. Existing decisions stay with the previous sample.

The sampler spreads up to 500 review copies across the current and preceding 47 months, shuffling within each month. It uses PhotoKit dates or exact Takeout sidecars and EXIF capture dates. It skips undated, unreadable, duplicate or failed inputs. It saves JPEGs at up to 1,800 pixels without source metadata, a private numeric results file and a seed. The source is never modified. Stored copies remain under ~/JharokhaPreview until you remove them. The helper does not save original files, names, locations or OCR text. Check your backup encryption before using personal data.

Apple Vision estimates image aesthetics and counts faces and words locally. These signals do not decide room safety. Indexed collections use local InsightFace groups for owner-assisted naming. All model-based room judging, paid APIs and publication remain blocked. The Gallery supports quality, date, and sample order.

## Development

Use Python 3.12 and uv. Run `uv sync --locked`, `git config core.hooksPath hooks`, `uv run pytest`, `uv run ruff check` and `uv run jharokha doctor`. Doctor exits 1 until the live M0 prerequisites are met. See [design decisions](docs/DESIGN.md) and [the original spec](docs/jharokha-spec-v3.md).

## Licence

MIT. See [LICENSE](LICENSE). The owner names in the code and tests are placeholders.
