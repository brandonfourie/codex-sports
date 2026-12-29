# codex-sports

## Matchday for iPhone

[Builds and downloads](https://github.com/brandonfourie/codex-sports/actions/workflows/ios.yml) · [Coverage and provider terms](Coverage.md) · [Signing instructions](Signing.md)

Native SwiftUI, iOS 17+, portrait iPhone. No backend or app account. The app starts with **no fixtures, no keys and no scheduled alerts**. It has no analytics, cloud sync, push registration, remote image requests or data collection workflow.

### First use

1. Pick Cricket, tap **Proteas Men**, review the selection and confirm. The Women tile and the action to select both are separate. Sport browsing changes no follows. Interest switches affect only Recommended. Skip reminders or opt into 30 minutes.
2. For an offline start use **Explore → +**. Select both teams and a competition, creating missing entries with New. Use the existing canonical tile when available. Pick a date, optional venue and time or TBC. Manual entries stay through refreshes and cache clearing. To correct a manual entry, delete it in match details and re-enter it.
3. For online schedules confirm your plan allows personal device use and caching. Under **gear → Updates**, choose Cricket Data, API-Sports Rugby or API-Sports Football. Save your personal key in each desired slot, test the connection, then tap **Sync now**. Testing checks API access only. It cannot prove season or team coverage. Pull down to refresh. Missing data stays missing.
4. For You opens on live play or the next scheduled date. Use Today or the calendar to browse earlier dates and results. A team, competition or sport follow admits the fixture once. Exclusions win. Saving only bookmarks the match. Swipe a follow to pin or remove it. Open a team or league in Explore for exclusions, schedules and available details.
5. Notification priority is match, team, competition, sport, global. If both teams have overrides, the larger offset wins. Off is -1. A match override can intentionally survive unfollowing. Quiet hours skip alerts at the trigger time in the chosen zone. The nearest 60 eligible triggers are reconciled after changes, foreground entry and refresh. Changes at the venue cannot reach the phone until a successful sync.

### Local behaviour

The phone restores a Codable library from Application Support before starting network work. The folder and shared snapshot are excluded from backup. Credentials use non-syncing, device-only Keychain items available after first unlock. The ephemeral client refuses redirects and displays fixed error messages. Never include keys, request traces, provisioning profiles or certificates in issues or CI. Cricket Data requires a query parameter. Treat diagnostic captures as sensitive.

Offline mode cancels the transports. Searching, changing follows, viewing cached scorecards, setting reminders and manual entry still work. Times are absolute instants with Johannesburg and 24-hour display by default. Time unknown is a date placeholder and schedules no alert. Provider status determines play and results. A Test can remain in progress across days. Live reports older than 15 minutes lose live prominence. Form uses previous reported results only.

Automatic schedule refresh is throttled after successful syncs. Foreground polling checks relevant matches every two minutes when enabled outside Low Power Mode. iOS decides whether to run background refresh. Score changes and wickets can only alert on fresh consecutive reports. Reopening after a long absence will not replay each event. A generic rugby score change does not identify a try. A calendar export opens Apple's editor with a one-hour editable block. This is a planning duration, not a predicted finish.

Full shares a limited, spoiler-filtered snapshot with WidgetKit, never the library or keys. Widget timelines are local. Start or stop a Live Activity in a fixture. Use a fresh session for later days of a Test. A stale activity needs a fresh app update. iOS limits session duration and reload timing, so updates while suspended and immediate widget redaction cannot be guaranteed. Spoiler mode clears delivered alerts, regenerates surfaces, suppresses score events and hides standings until safe. Core omits these extensions and controls.

Preferences export contains selections and settings, including fixture IDs, without keys or match records. Choose **On My iPhone** to keep exports local. Clear cache keeps manual games, keys and preferences. Reset all removes them. System notification permissions and local rate-limit counters are separate.

### Build and download

Open **Matchday.xcodeproj** in Xcode. Choose the shared **Matchday-Full** or **Matchday-Core** scheme, an iPhone simulator and Product → Test. The project setting APP_TITLE controls the display name. Search for Matchday to change remaining copy and packaging names. No dependency manager is required. Run `swift test` for the Foundation domain and adapter tests on Linux or macOS.

The [workflow](.github/workflows/ios.yml) runs on pull requests, pushes to main and manual dispatch. It selects Xcode 26.3 on [macos-15-intel](https://github.com/actions/runner-images/blob/main/images/macos/macos-15-Readme.md) and an available iPhone, preferring 12 Pro Max. Each job runs simulator unit and UI tests before a Release build for generic iOS with signing disabled. It packages Payload, tests the ZIP, extracts it again and checks plists, identifiers, executable permissions, arm64 and the expected extension count. No Apple or sports credentials are used.

Open a **successful** run and download its artifacts while signed in to GitHub. Unzip the artifact wrapper once. Inside are **Matchday-Full-unsigned.ipa** or **Matchday-Core-unsigned.ipa** and a corresponding .sha256 file. Run `shasum -a 256 -c *.sha256` per extracted folder. These files need your signature before installation. Both editions use the same application ID and replace one another when signed identically.

### Physical iPhone checklist

- On a 12 Pro Max check light and dark appearance, largest text, VoiceOver, reduced motion, search, calendar and time-zone changes. Confirm an away Proteas Men fixture appears once and a Women fixture appears only with its own follow or broader scope.
- Sync, enable airplane mode and relaunch. Change follows, create a near-term manual game, set a reminder and lock the phone. Test denied permission, quiet hours and actual delivery. Terminate the app before tapping the alert and verify the right match opens. After a provider postponement, refresh and confirm the previous reminder is gone.
- On Full add all three widgets in each size. Check sharing, deep links, spoiler mode, activity start, stale state, restart and finish. Check Dynamic Island separately on compatible hardware. With no group access verify the phone still works. On Core confirm extension controls are absent.
- Test a clean install without keys, replacement/removal of a key, restricted season, rate limit and interrupted refresh. Confirm the previous schedule remains. Export, clear cache, restore preferences and verify no credential appears in the export.
