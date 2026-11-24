# URL Scheme

Status: Active

## 1. Identity & Supported Commands

- **Bundle identifier**: `com.cueseeker.app` (environment preferences suites remain isolated as `com.cueseeker.release` and `com.cueseeker.debug`).
- **Scheme**: `cueseeker` (case-insensitive scheme and host; path must be empty or `/`; user info, port, fragments, unknown/duplicate query keys, and malformed percent-encoding are ignored with zero state mutation or error UI).

Supported URLs:

```text
cueseeker://search?q={{keyword}}
cueseeker://cue?id={{CueID}}
```

- **`search`**: Requires exactly one `q` parameter whose percent-decoded, whitespace-trimmed text is non-empty.
- **`cue`**: Requires exactly one `id` parameter decoding to a positive base-10 `Int64` `CueID`.

## 2. Apple Event Delivery

`AppDelegate` registers the `kInternetEventClass` / `kAEGetURL` handler before launch finishes. During cold startup, only the latest pending valid command received before main-window creation is retained and executed once ready; while running, valid commands execute immediately on `@MainActor`, superseding any unfinished prior URL intent without cancelling background folder indexing or DB maintenance.

## 3. Search Routing & `Play First Search Result`

Every valid `search` URL preserves the persisted Workbench facet Filter, clears any cue-context search state, updates the shared `SearchStore` query, and runs through the shared non-debounced `startSearch` pipeline:

- **`Play First Search Result` (`Settings > General > Deep Link`) is `Off` (default)**:
  - If Playback is currently active, pause playback as required for modal entry and open `Command Panel` on `Search Results` (replacing the query in place if already open).
  - Otherwise, route to Workbench `Search`.
- **`Play First Search Result` is `On`**:
  - Wait for the formal first-page `SearchStore` projection (filtered by any active Workbench facet Filter) without bringing an intermediate Search screen to the front on cold/background launch.
  - **Non-empty projection**: Open the first filtered result via the standard Search-result playback path (reusing the active player session on same-video seek or replacing media in place without collapsing Playback), set Workbench `Search` as the Playback Return Context, and then bring the main window forward.
  - **Empty or failed projection**: Fall back to `Command Panel` `Search Results` if Playback is active, or Workbench `Search` otherwise.

## 4. Cue Playback & Markdown Link Serialization

- **`cueseeker://cue?id={{CueID}}`**: Resolves `CueID` and its active video match, opens playback with a single-item `Cue` playlist (`Playback Overlay` `Playlist` shows that single `Cue`), applies standard cue auto-pause / auto-switch preferences, and restores Workbench `Search` on close. Unavailable `CueID`s are ignored without fallback search.
- **Markdown deep-link copy**: Emits `[Cue text](cueseeker://cue?id={CueID})`, joining trimmed non-empty lines across LF/CRLF/CR/Unicode breaks with single ASCII spaces, backslash-escaping `\\`, `[`, `]`, `<`, `>`, `*`, `_`, `` ` ``, `~`, `&`, and `|`, and falling back to `Cue #{CueID}` when normalized text is empty.
