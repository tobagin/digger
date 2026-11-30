# Changelog

All notable changes to Digger will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [2.10.0] - 2026-11-30

### Added
- **Side-by-Side & Custom Resolver Comparison (`Ctrl+M`)**: Add any custom IPv4, IPv6, or hostname DNS resolver (including custom ports like `10.0.0.53:5353`) alongside presets and System Default, persisted across sessions in GSettings (`custom-comparison-servers`). Results now render in a responsive two-column side-by-side layout (collapsing to one column on narrow windows), highlight differing records and response statuses (`SUCCESS` vs `NXDOMAIN`/`TIMEOUT`) with **Differs** badges for split-DNS / VPN debugging, and show the actual responding resolver IP under System Default.
- **Custom DNS Port Support**: Accept `host:port`, `host#port`, and `[ipv6]:port` endpoints (translated to `dig -p <port>`) across DNS queries, comparisons, and generated `dig` commands.
- **Responding Server & Response Flags**: Parse `;; SERVER:` and DNS header flags (`AD`, `AA`, `TC`) from `dig` output and display them in Query Statistics and System Default comparison cards.
- **Per-Watch Resolvers in Domain Monitor (`Ctrl+Shift+W`)**: Optionally specify a custom DNS server per watched domain (persisted in `monitors.json`) and dynamically reschedule when `monitor-interval-minutes` changes.
- **DNSBL Domain Resolution (`Ctrl+Shift+B`)**: Resolve domain names to their IPv4 `A` record automatically before checking RBLs, with clear inline error feedback for IPv6, `NXDOMAIN`, or malformed input.
- **Pre-Filled Tool Dialogs**: Opening Comparison, Propagation, DNSSEC Chain, Subdomain Scan, Threat Check, or DNSBL while viewing a lookup now pre-populates the active domain/IP.
- **Expanded Automated Test Suite**: Added unit test suites `tests/test-comparison.vala`, `tests/test-dns-query.vala`, and `tests/test-services.vala` (7 test suites total) and expanded CI to test both development and production builds with strict GSettings schema validation.

### Changed
- **Parallel Server Comparison**: `ComparisonManager` now queries all selected DNS servers concurrently with deterministic result ordering and cancellation support when closing the dialog or starting a new comparison.
- **Query Cancellation**: Propagated `GLib.Cancellable` into `DnsQuery` subprocesses so superseded or cleared lookups cancel cleanly without leaving orphaned `dig` processes.
- **Localization Setup**: Wired `GETTEXT_PACKAGE` / `LOCALEDIR` initialization in `Main.vala` and refreshed `po/POTFILES` to match the current source tree.

### Fixed
- **Copy as `dig` Command**: Recognized `"System default"` in `CommandGenerator` so default lookups no longer generate `dig @'System default'`, and included `-x`, `+dnssec`, and `-p` flags accurately.
- **DNSSEC Validation Accuracy**: Extracted `RRSIG` records returned directly inside `+dnssec` `DNSKEY`/`DS` responses (avoiding false `BOGUS` verdicts when resolvers reject bare `QTYPE=RRSIG`) and marked `DNSKEY`/`DS` `SERVFAIL` as `BOGUS` even when the parent `DS` carries `AD=true`.
- **dig Parsing & Input Validation**: Preserved internal spaces inside quoted `TXT` records, mapped `REFUSED` errors, tightened IPv6 domain validation, validated `dns_server` arguments before invoking `dig`, and demoted expected DNS timeouts from `critical()` to `warning()`.
- **GTK4 / Libadwaita Runtime Warnings & Dialog Bugs**: Moved invalid widget-level `Adw.Breakpoint` declarations to `DiggerWindow` via `compact-layout` properties, added minimum sizes to breakpoint-using dialogs, fixed GObject construction-order `NULL` manager bugs in `TemplateLibraryDialog` and `BatchLookupDialog`, and guarded WHOIS / Threat Intel / DNSSEC async callbacks against stale result overwrites.

## [2.9.3] - 2026-11-27

### Fixed
- **Flatpak Manifest**: Corrected Anitya `project-id` entries in `x-checker-data` for `liburcu` (`7134`) and `bind-dig` (`383859`).
- **Flathub Release Automation**: Pinned the dereferenced `commit` hash alongside `tag` in generated Flathub manifests to satisfy Flathub linter checks.

## [2.9.2] - 2026-11-27

### Changed
- **Dependencies**: Bundled BIND (`dig`) updated from 9.20.29 to 9.20.31.
- **Documentation**: Updated installation instructions to note official Debian & Ubuntu package availability (#23).
- **CI**: Updated GitHub Actions workflows to current major versions (`checkout@v7`, `upload-artifact@v7`, `download-artifact@v8`, `action-gh-release@v3`).

## [2.9.1] - 2026-10-04

### Fixed
- **Crash with a custom DNS server**: Lookups with any server other than System Default segfaulted, because the `dig` argument list passed to `Subprocess.newv` was not NULL-terminated (#22).
- **Command output handling**: Output from `dig`, `whois` and the VirusTotal API is now copied by length instead of being read as a NUL-terminated string.

## [2.9.0] - 2026-10-01

### Added
- **IPv6 Connectivity Testing**: Dual-stack capability detection (socket probe), IPv6 reachability via `dig -6` with timeout handling, AAAA resolution over IPv6 transport with NXDOMAIN/SERVFAIL/TIMEOUT mapping, non-blocking UI affordance (reachability status + resolver response + AAAA list with copy), and GLib.Test coverage for detection/reachability/AAAA verification — DIGG-004.
- **Query Templates & Macros**: Persisted Template Library to create/save/load/delete named query templates with `{{param}}` substitution (e.g., `{{subdomain}}.example.com` MX @ 1.1.1.1), file-backed `templates.json` with restart survival, apply populates domain/record type/DNS server/flags and can execute immediately, 26 GLib.Test cases covering CRUD and substitution — DIGG-003.
- **DNS Record Validator**: RFC syntax + compliance checks for A/AAAA/CNAME/MX/TXT/NS/SOA, structured result with errors vs warnings (CNAME co-existence RFC 1034, MX target RFC 2181, SOA RFC 1035, TXT RFC 1035/RFC 4408), pure synchronous non-blocking validator, per-type and set-level unit tests — DIGG-002.
- **Malware Domain Checking**: VirusTotal (domains + IPs) + Spamhaus DBL threat intelligence, deterministic 0-100 safety scoring with worst-of verdict aggregation, historical submission dates, LRU+TTL caching, rate-limit cooldown handling, dedicated "Malware Domain Check" dialog (Ctrl+Shift+T) and opt-in Threat Intelligence section in query results, JSON/CSV/TXT export support, and GSettings keys (threat-intel-enabled, virustotal-api-key, threat-intel-cache-ttl).
- **Automated Test Suite**: First GLib.Test harness (`tests/test-threat-intel.vala`) covering scoring, DBL codes, aggregation, parsing, display helpers, cache, and rate limiting; wired into `meson test` and CI.

### Changed
- **Runtime**: Updated to the GNOME 51 runtime.
- **Dependencies**: Bundled BIND updated from 9.16.48 to 9.20.29; the 9.16 branch is end-of-life and no longer published upstream.
- **Dependencies**: Bundled libuv updated to 1.53.0.
- **Dependencies**: libgee is now taken from the GNOME runtime instead of being built from source.
- **Cleanup**: Removed dead code and deduplicated toast/dialog boilerplate.

### Removed
- **DNS-over-HTTPS**: Dropped the unused DoH implementation and removed it from the feature list. The code was never wired into the UI, so the advertised DoH support was never reachable; plain DNS and DNSSEC validation are unaffected.

### Fixed
- **DNSSEC**: `dig` is now built with OpenSSL, so DNSSEC signatures are actually validated. The previous build disabled crypto entirely, which left the AD flag unset on signed responses.


## [2.8.0] - 2026-07-17

### Added
- **DNS Propagation Check**: Query a record across eight public resolvers in parallel and flag any that disagree with the consensus (`Ctrl+Shift+G`).
- **Subdomain Enumeration**: Discover live subdomains from a built-in wordlist using bounded-concurrency lookups (`Ctrl+Shift+E`).
- **DNSSEC Chain of Trust**: Visualize the chain from the TLD down to the domain, showing DNSKEY/DS presence at each level (`Ctrl+Shift+K`).
- **Domain Monitoring**: Watch domains for record changes and receive a desktop notification when they change; check interval configurable via settings (`Ctrl+Shift+W`).
- **Continuous Integration**: Added a GitHub Actions workflow that builds the project on every push and pull request.

### Security
- **DoH Parser**: Fixed an out-of-bounds read when parsing malformed DNS-over-HTTPS responses, and added protection against compression-pointer loops.
- **Input Validation**: Reverse lookups and WHOIS queries now validate their input before it reaches the command line.
- **Exports**: Guarded CSV output against spreadsheet formula injection and escaped control characters in JSON output.
- **Command Generation**: Replaced hand-rolled shell escaping with a correct implementation.

### Changed
- **Secure DNS**: DNS-over-HTTPS now uses RFC 8484 unpadded base64url and renders CNAME/NS/PTR/MX/TXT/SOA/SRV records instead of raw hex.
- **DNS Server Comparison**: Aligned the action button styling with the other dialogs.
- **Query Presets**: Removed a non-selectable "System Presets" divider from the preset dropdown.
- **Cleanup**: Removed roughly 1,200 lines of unused code.

### Fixed
- **About**: Corrected the developer name shown in the About dialog.


## [2.7.1] - 2026-06-07

### Fixed
- **Window**: Increased default window height so the "Look up DNS records" button is fully visible on launch (#19).


## [2.7.0] - 2026-06-03

### Changed
- **Runtime**: Updated to the GNOME 50 runtime.
- **Dependencies**: Bundled libuv updated to 1.52.1.
- **Dependencies**: Bundled whois updated to 5.6.6.


## [2.6.1] - 2026-01-12

### Added
- **Project Badges**: Added "Get it on Flathub" and Ko-fi badges to README.
- **Branding**: Added official branding colors for Flathub.

### Changed
- **Documentation**: Simplified README structure and improved build instructions.
- **Metadata**: Shortened summary and refined description for better app store presentation.


## [2.6.0] - 2026-01-07

### ✨ Added

- **DNS Blacklist (DNSBL) Checking**: Multi-provider RBL compliance tool with parallel query execution for Spamhaus, SpamCop, Barracuda, and more.
- **DNS Performance Monitoring**: Real-time latency visualization graphs for Google, Cloudflare, and Quad9 with health statistics.
- **Keyboard Shortcuts**: Quick access via `Ctrl+Shift+B` (DNSBL Check) and `Ctrl+Shift+P` (Performance Monitor).
- **WHOIS Integration**: Completed domain registration lookup with intelligent caching and privacy guard detection.
- **Command Export**: One-click generation of `dig` and `curl` commands from GUI queries.

### 🎨 Changed

- **New Icons**: Fresh new application icons (Thanks to @oiimrosabel).
- **Dialog UI**: Moved primary action buttons to bottom headerbar title widget for better ergonomics.

## [2.5.0] - 2025-12-09

### Added
- **HTTPS Record Support** - Full support for HTTPS (Type 65) DNS records
- **DNSSEC Support** - DNSSEC signature verification and detailed TTL display
- **IDN Support** - Improved validation for Internationalized Domain Names

### Changed
- **Renamed Any Query** - Changed "All records" to "Any records" to better reflect RFC 8482 behavior
- **Spellcheck** - Fixed missing Hunspell dictionaries configuration


## [2.4.0] - 2025-11-05

### Added
- **Responsive Mobile UI** - Full adaptive layout support for mobile devices
  - libadwaita 1.6+ breakpoint system for desktop, tablet, and mobile form factors
  - Responsive layouts adapt to screen widths from 360px to 1920px+
  - Touch-friendly 44x44px minimum button sizes on mobile
  - Vertical stacking of controls on narrow screens (<768px)
  - Adaptive dialogs and popovers for mobile usability
  - Full feature parity across all screen sizes
  - Tested at mobile (360x640), tablet (768x600), and desktop (900x700+) breakpoints
  - Main content area with vertical scrolling for mobile navigation
  - DNS Quick Presets buttons stack vertically on mobile to prevent UI overflow
  - Autocomplete suggestions sized appropriately for narrow screens (260x150px tablet, 180x130px mobile, centered to prevent overflow)
  - Removed nested ScrolledWindows for clean, predictable scrolling behavior
  - **Native mobile bottom sheet for history**: Conditional presentation of query history as bottom sheet dialog on mobile (<768px) and popover on desktop (≥768px)
  - History dialog with search, filtering, and quick domain selection on mobile
  - Autocomplete popover sized progressively for screen size - keeps consistent UX without disruptive full-screen dialogs
  - Width-aware history UI automatically switches between mobile and desktop presentations
- **WHOIS Integration** - Comprehensive domain registration information lookup
  - Automatic WHOIS lookup option for DNS queries (opt-in via preferences)
  - Intelligent caching system with configurable TTL (default: 24 hours)
  - Rich WHOIS data display in results view with expandable sections
  - Registrar, creation/update/expiration dates, nameservers, and domain status
  - Privacy protection detection for redacted WHOIS records
  - Cache/fresh data indicators
  - Full export support in JSON, CSV, and text formats
  - Configurable timeout settings (5-120 seconds)
  - Cache management with clear cache option in preferences
  - Copy buttons for individual WHOIS fields
  - Bundled whois command (v5.5.22) for Flatpak sandbox compatibility
  - Graceful degradation when whois command is unavailable
  - Async operation that doesn't block DNS query completion
- **Command Export Feature** - Generate equivalent dig and DoH curl commands from GUI queries
  - "Copy as dig command" button in results view with terminal icon
  - Full support for all query parameters (record types, servers, DNSSEC, trace, short output)
  - Shell-safe command escaping for special characters
  - Batch script generation with executable permissions
  - DoH curl command generation for Cloudflare, Google, and Quad9 endpoints
  - Toast notifications for successful clipboard copy
  - Educational tool to help users transition from GUI to CLI

### Fixed
- Development build now shows "Digger (Devel)" in application launchers to differentiate from production version

## [2.3.0] - 2025-10-20

### Added
- **Custom Icons** - Added fastest-server, slowest-server, average-query-time, and query-time symbolic icons
- **Semantic Record Type Icons** - Visual icons for DNS record types (A, AAAA, MX, CNAME, NS, TXT, SOA, PTR, SRV)
- **System Default Display** - Shows "System Default (localhost)" for clarity when using default DNS server
- **Menu Integration** - Added Batch Lookup and Compare DNS Servers to Tools menu for better discoverability

### Changed
- **Redesigned Comparison Dialog** - Two-page architecture (Setup → Results) for cleaner, focused interface
- **Sequential Async Queries** - Comparison uses 50ms yields between queries to keep UI fully responsive
- **Reusable Rows Pattern** - Statistics rows created once and updated instead of removed/recreated
- **Set-Based Discrepancy Detection** - Order-independent comparison eliminates false positives
- Migrated from PNG to SVG application icon for better scalability
- Updated build system to install scalable SVG icon
- Removed PNG icon variants from build configuration

### Fixed
- **Critical UI Freeze** - Comparison dialog no longer freezes UI during multi-server queries
- **Results Accumulation Bug** - Comparison results now properly clear between runs
- **Discrepancy False Positives** - DNS records in different order no longer trigger false discrepancy warnings

### Improved
- **Enhanced Export** - Full JSON/CSV/TXT export with smart filename generation for comparison results
- **Performance Optimization** - Reusable widgets eliminate creation/destruction overhead in results display
- Icon quality on high-DPI displays
- Reduced package size by using single SVG icon instead of multiple PNG variants

## [2.2.0] - 2025-10-09

### Added
- **Export Manager** - Export query results to JSON, CSV, plain text, or DNS zone file formats
- **Favorites System** - Star and save frequently queried domains with record types
- **Batch Lookup** - Import and query multiple domains from CSV/TXT files with progress tracking
- **Server Comparison** - Compare DNS responses across multiple servers with discrepancy detection
- **DNS-over-HTTPS (DoH)** - Secure DNS queries with support for Cloudflare, Google, Quad9, and custom endpoints
- **DNSSEC Validation** - Verify DNSSEC chain of trust with DNSKEY, DS, and RRSIG record validation
- **Advanced Preferences** - Configure DoH providers and DNSSEC validation settings
- **Enhanced About Dialog** - Comprehensive about dialog with automatic release notes display

### Changed
- Updated keyboard shortcuts to Libadwaita 1.8 ShortcutsDialog API
- Renamed all Vala files to PascalCase naming convention
- Organized source code into logical folders (dialogs, models, services, managers, widgets, utils)
- Organized Blueprint UI files into dialogs and widgets folders
- Moved screenshots to data folder for better organization

### Improved
- Stability with defensive null checks for GSettings
- Enhanced metainfo with comprehensive v2.2.0 release notes
- Better error handling throughout the application

## [2.1.4] - 2025-09-18

### Added
- Comprehensive project links: help, donations, contact, and contribution
- Enhanced AppStream metadata for better app store integration

### Improved
- Project visibility and user support resources

## [2.1.3] - 2025-09-18

### Changed
- Updated to GNOME runtime version 49

### Improved
- Compatibility with latest GNOME platform

## [2.1.2] - 2025-09-15

### Fixed
- Application crash when changing DNS servers via combo row dropdown
- Application crash when using DNS quick preset buttons (Google, Cloudflare, Quad9)
- Index out of bounds error in DNS server selection handler

### Improved
- DNS server dropdown stability and reliability

## [2.1.1] - 2025-08-25

### Added
- Complete GitHub Actions automation for Flatpak releases with zero-maintenance workflow
- Automatic Flathub PR creation on tag push with cross-repository integration
- Implemented proper branch-based PR creation for protected repositories
- GitHub API integration for automated pull request creation
- Enhanced manifest validation and error handling with comprehensive checks
- Automated branch cleanup to prevent conflicts
- External data checker for dependency updates and automatic version detection
- Professional What's New dialog with About integration
- Comprehensive Flatpak-Flathub automation guide for developers
- Automatic commit hash and version tracking

### Changed
- Convert appdata.xml to metainfo.xml format for standards compliance
- Simplified preferences dialog layout with cleaner page groupings
- Streamlined automation workflow with simplified GitHub Actions
- More reliable and maintainable automation system with manual control over updates

### Fixed
- Workflow to properly handle Flathub's master branch requirements
- Git push conflicts and improved branch handling for manifest updates
- Fast-forward issues with enhanced workflow robustness

### Improved
- Zero-maintenance releases with full Flathub integration

## [2.1.0] - 2025-08-24

### Added
- Comprehensive DNS behavior defaults: reverse lookup, trace path, short output, auto-clear form
- Configurable query timeout setting (5-60 seconds) with real-time application
- Default DNS server preference with full preset integration
- Display customization: query time display, TTL highlighting, compact results layout
- Auto-clear form functionality to clear domain field after successful queries
- Comprehensive preference validation and fallback mechanisms

### Changed
- Completely reorganized preferences into 4 logical pages: General, DNS Settings, Display, and Data
- Synchronized record type lists between preferences and query form for consistency
- Enhanced settings initialization with proper timing to prevent null reference errors
- Improved preferences loading and saving with dynamic record type support

### Fixed
- Critical bug where default record type preference wasn't being applied on startup
- GLib settings initialization issues in development builds

## [2.0.9] - 2025-08-24

### Added
- "What's New in Version X.X.X" alert dialog on first run after update

### Changed
- Replaced About dialog auto-navigation with clean AlertDialog for release notes
- Improved release notes formatting with compact bullet points
- Better text conversion from HTML with single-line spacing
- Cleaner presentation without empty rows between items

### Improved
- Automatic display with 500ms delay for smooth transition

## [2.0.8] - 2025-08-24

### Added
- Comprehensive keyboard shortcuts including F1 for About and Ctrl+, for Preferences
- Dynamic release notes loading from appdata/metainfo XML files
- Automatic release notes version tracking and display
- Enhanced About dialog with developers, designers, and artists credits
- Source code link to About dialog for easy repository access
- GTK Project Team and Contributors to acknowledgements
- Application description (comments) field to About dialog

### Changed
- Replaced separate What's New dialog with automatic About dialog display on version updates
- Simplified keyboard shortcuts dialog with cleaner text-based display
- Updated website URL to new GitHub Pages location
- Reorganized build scripts to scripts folder for better project structure

### Removed
- Redundant What's New functionality in favor of unified About dialog

### Improved
- Version detection for showing release notes on first run after update

## [2.0.7] - 2025-08-24

### Added
- Comprehensive keyboard shortcuts dialog with individual key badges and Ctrl+? access
- What's New dialog system that automatically shows new features on version updates
- Support questions link to GitHub Discussions for community help
- Integrated What's New access directly from About dialog for better discoverability
- Dynamic content loading from application metadata for future releases

### Changed
- Completely reorganized main menu with logical grouping and visual separators
- Enhanced keyboard shortcuts display with separate labels for each key combination
- Improved dialog layouts with professional header bars and fixed action buttons

### Improved
- Enhanced About dialog with acknowledgements to GNOME, libadwaita, Vala, BIND, and GTK teams

## [2.0.6] - 2025-08-17

### Changed
- Updated application screenshots with latest interface improvements
- Fixed repository URLs to point to correct GitHub location
- Corrected homepage and issue tracker links in AppData
- Updated about dialog URLs for consistency

## [2.0.5] - 2025-08-17

### Fixed
- Restored correct developer name to "Thiago Fernandes"
- Fixed project license to proper "GPL-3.0-or-later" SPDX identifier
- Restored original summary text for consistency

### Improved
- Flathub review compatibility by maintaining established metadata

## [2.0.4] - 2025-08-17

### Fixed
- AppStream screenshot URLs to point to correct repository
- Added proper XML language attributes for AppStream compliance
- Improved XML formatting to meet AppStream specification
- Resolved flatpak-builder-lint validation issues

## [2.0.3] - 2025-08-17

### Changed
- Fixed AppStream screenshot URLs for proper web validation
- Corrected repository URLs throughout documentation
- Updated README with accurate version information and installation instructions

### Improved
- Documentation clarity and removed obsolete information

## [2.0.2] - 2025-08-17

### Added
- OARS content rating for AppStream compliance

### Changed
- Fixed screenshot references to use bundled local files
- Removed unnecessary Flatpak filesystem permissions
- Enhanced README with comprehensive screenshots showcase

### Improved
- AppStream metadata validation

## [2.0.1] - 2025-08-17

### Added
- Comprehensive application screenshots showcasing all major features

### Changed
- Enhanced autocomplete dropdown behavior for better user interaction
- Improved DNS error handling for NXDOMAIN and other response statuses
- Fixed history icon theme adaptation for proper light/dark mode support
- Cleaned up Flatpak permissions following security best practices

### Improved
- General UI polish and stability improvements

## [2.0.0] - 2025-08-17

### Added
- Complete rewrite in Vala for improved performance and native integration
- Advanced DNS options including reverse lookups and trace queries
- Comprehensive query history with search and filtering capabilities
- Support for additional DNS record types (SRV, PTR)
- Dynamic app ID system with blueprint UI templates
- Better keyboard shortcuts and productivity features
- Optimized for better desktop and mobile compatibility

### Changed
- Enhanced modern GTK4/libadwaita interface with improved user experience
- Improved domain autocomplete functionality
- Enhanced clipboard integration and one-click copying

### Improved
- Native performance through Vala implementation
- Better integration with GNOME desktop environment

## [1.0.1] - 2025-07-14

### Changed
- Refreshed application icon with improved visual design

### Improved
- Better integration with modern desktop environments

## [1.0.0] - 2025-07-10

### Added
- Query history with advanced search and filtering
- Advanced DNS query options and configurations
- Modern GTK4/libadwaita interface
- Full support for all common DNS record types

## [0.2.2] - 2025-07-10

### Changed
- Removed scalable icon directory references
- Updated icon documentation and verification scripts

## [0.2.1] - 2025-07-10

### Fixed
- Corrected version information in about dialog
- Updated Flatpak manifest
- Ensured version consistency across components

## [0.2.0] - 2025-07-10

### Added
- Bundled dig command (BIND 9.16.48)

### Changed
- Eliminated system DNS tool dependencies

### Improved
- Sandbox compatibility

## [0.1.0] - 2025-07-07

### Added
- Initial release
- Support for A, AAAA, MX, TXT, NS, CNAME, and SOA record types
- Custom DNS server specification
- GTK4/LibAdwaita interface
- Structured results display

---

## Release Types

- **Major** (X.0.0): Breaking changes, major rewrites, or significant architectural changes
- **Minor** (0.X.0): New features, enhancements, and non-breaking changes
- **Patch** (0.0.X): Bug fixes, minor improvements, and maintenance updates

## Links

- [GitHub Repository](https://github.com/tobagin/digger)
- [Issue Tracker](https://github.com/tobagin/digger/issues)
- [Flathub Page](https://flathub.org/apps/io.github.tobagin.digger)
