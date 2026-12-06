# URL Scheme

Status: Active

## 1. Identity & Supported Commands

- **Bundle identifier**: `com.cueseeker.app` (environment preferences suites remain isolated as `com.cueseeker.release` and `com.cueseeker.debug`).
- **Scheme**: `cueseeker` (case-insensitive scheme and host; user info, password, and port are forbidden).

Supported URLs:

```text
cueseeker://search?q={{keyword}}
cueseeker://cue?id={{CueID}}
```

- **`search`**: Accepts `cueseeker://search?q=...` and `cueseeker://search/?q=...` (case-insensitive scheme and `search`). Everything after `?q=` is captured as the raw keyword tail without splitting on unencoded `&` or truncating at unencoded `#`. The raw tail undergoes UTF-8 safe lenient percent-decoding: only maximal consecutive `%XX` byte runs forming valid UTF-8 scalar sequences are decoded, while bare `%`, non-UTF-8 hex escapes (such as `%be`), `+`, `&`, `#`, quotes, brackets, pipes, and spaces stay literal. Invisible control characters (`U+0000...U+001F` excluding `\t`/`\n`/`\r`, `U+007F...U+009F`, and `U+FEFF`) are stripped, line breaks fold to single spaces, edges are trimmed, and queries are capped at 512 characters. Any `search` URL not starting with `?q=` (or `/?q=`) or empty after sanitization is treated as invalid.
- **`cue`**: Requires an empty or `/` path, no fragment, and a single `id` parameter decoding to a positive base-10 `Int64` `CueID`.

## 2. Apple Event Delivery & Validation Feedback

`AppDelegate` registers the `kInternetEventClass` / `kAEGetURL` handler before launch finishes and forwards the raw URL string to `AppCoordinator.handleURLSchemeURLString(_:onPresentationReady:)`. During cold startup, only the latest pending raw URL string received before main-window creation is retained and executed once ready; while running, URLs execute immediately on `@MainActor` without cancelling background folder indexing or DB maintenance.

URL validation runs before surface-layer checks. Invalid URLs and post-sanitization empty search queries leave pages, overlays, open menus, playback, and active search tasks untouched, bring the main window forward, and show the `Invalid Deep Link` warning Toast.

## 3. Modal Interception, Menu Dismissal & Surface Routing

Independent `Settings` window state never blocks or participates in deep-link interception. Whenever any higher `InterfaceLayer` opens on a window, `InterfaceLayerRegistry.setOpen(_:true)` synchronously dismisses open menus owned by lower layers (`owner < layer`). On the main window, incoming deep links follow a strict four-step funnel (URL validation -> modal interception -> library `CueID` lookup -> synchronous menu dismissal and routing); every non-routing branch preserves open menus untouched, while actual routing calls `interfaceLayers.menuGate.dismissAllOpenMenus()` synchronously beforehand (releasing `OpenMenuToken` and lifting `CueSeekerMainWindow.isFocusLocked` before requesting Workbench search-field focus):

- **Main-window modal `Dialog` open** (`activeDialogAccessibilityID() != nil || interfaceLayers.hasOpenDialog`): Both `search` and `cue` links are intercepted without closing the dialog or open menus, mutating UI or playback, or cancelling active search tasks; the main window is brought forward and shows the `Close Current Dialog First` warning Toast.
- **`cueseeker://search?q={{keyword}}`**: Preserves the persisted Workbench facet Filter and sort order, clears any ad-hoc filter set and navigation snapshot, synchronously dismisses all open main-window menus, and runs the formal non-debounced search pipeline:
  - If Playback is currently visible (pure `Player`, `Playback Overlay`, or `Command Panel`), suspends playback as needed for modal entry and opens or updates `Command Panel -> Search Results` in place.
  - Otherwise routes to `Workbench -> Search`, runs the formal search, exits table selection mode if active, and requests end-caret focus on `AccessibilityNodeID.workbenchToolbarSearchField` via `workbenchAccessibility.focusTextInput` (replayed on bind when unmounted, including cold launch, background wake, and same-query re-entry).
- **`cueseeker://cue?id={{CueID}}`**: Never cancels underlying `SearchStore` query tasks:
  - If `Command Panel` is open (with no modal `Dialog` above it), intercepts without closing `Command Panel`, open menus, or changing playback, bringing the main window forward and showing the `Close Command Panel First` warning Toast.
  - Otherwise resolves `CueID` asynchronously against the library database. If available, synchronously dismisses all open main-window menus and opens playback with a single-item `Cue` playlist (dismissing `Playback Overlay` if open, applying standard cue auto-pause / auto-switch preferences, and keeping the existing playback return behavior). If absent or no longer in the library, preserves current UI, open menus, and playback state, brings the main window forward, and shows the `Cue Not in Library` warning Toast.

## 4. Markdown Link Serialization

- **Markdown deep-link copy**: Emits `[Cue text](cueseeker://cue?id={CueID})`, joining trimmed non-empty lines across LF/CRLF/CR/Unicode breaks with single ASCII spaces, backslash-escaping `\\`, `[`, `]`, `<`, `>`, `*`, `_`, `` ` ``, `~`, `&`, and `|`, and falling back to `Cue #{CueID}` when normalized text is empty.
