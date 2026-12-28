# iOS-App-Deploy

Builds my iOS apps and installs them on my iPhone over Wi-Fi or USB, from a menu bar app ("iOS App Deploy") or the terminal. Both use the same script, `scripts/deploy-ios.sh`.

## Quick start

Needs Xcode, `uv`, and [certificate-expiration](https://github.com/momonala/certificate-expiration) in `~/code/projects/`. Apps with a `project.yml` also need `xcodegen`. Battery and installed-profile details need `uv tool install pymobiledevice3`.

```bash
cp config.example.json config.json   # then set the phone's UDID (xcrun devicectl list devices) and the apps
scripts/deploy-ios.sh trace          # deploy one app; --help lists the options
./build.sh                           # build the menu bar app, install it to ~/Applications and open it
swift test
```

## How it works

A deploy finds the phone, clears this app's provisioning profiles (and the shared wildcard one) if they're about to expire, builds, installs, launches, and records the expiry date in Google Calendar with `cert-exp`. The calendar event the day before expiry is the reminder to redeploy: nothing redeploys on its own.

The script builds whatever is checked out in the app's repo, including uncommitted changes. If there's a `project.yml` next to the Xcode project, it runs `xcodegen` first. The build number is the repo's commit count.

After an install, the script saves a copy of the app's profile and a JSON record (commit, branch, version, duration). The menu bar app reads those, so terminal deploys show up too and clear an earlier failure. If the phone reports a profile that expires later, such as after a deploy from Xcode, that date wins.

In the menu bar app:

- **Deploy All** deploys every ticked app at once, without launching them on the phone.
- **Refresh** rereads the phone, its battery and its crash reports. It never deploys.
- **A blue label** on an app means the repo's committed files differ from what's installed. Uncommitted changes don't count.
- **An orange expiry date** means the profile has `thresholdDays` or fewer left.
- **The footer** shows the menu bar app's own version and the commit it was built from.

Battery and installed profiles are only readable over Wi-Fi while "Show this iPhone when on Wi-Fi" is ticked in Finder, and not always then. The last good battery reading is shown with its time.

## Configuration

`config.json` is gitignored. Top-level fields:

| Field | What |
|-------|------|
| `device` | name and UDID of the phone. Without `-d`, the script deploys only to this one |
| `thresholdDays` | days left at which a deploy replaces a profile instead of reusing it |
| `appStoreConnect` | optional `keyId` and `issuerId`, see below |
| `apps` | the apps, in display order |

Each app needs `id`, `name`, `repo`, `project`, `scheme` and `bundleId`. Optional fields, for projects that aren't a plain app:

| Field | Default | What |
|-------|---------|------|
| `product` | `scheme` | name of the built `.app` |
| `buildAction` | `build` | xcodebuild action, e.g. `build-for-testing` |
| `buildSettings` | none | extra `KEY=VALUE` build settings, e.g. `DEVELOPMENT_TEAM` |

For a test runner such as WebDriverAgent, `bundleId` is the installed one, ending in `.xctrunner`.

### Apple account

Creating or renewing a profile needs access to the Apple developer account. By default that's the account signed in to Xcode, which command-line builds can't always see: they fail with "No Accounts". An App Store Connect API key avoids that.

1. In App Store Connect, under Users and Access > Integrations, create a team key and download the `.p8`. It can only be downloaded once.
2. Store it in the Keychain. It's base64-encoded because a multi-line secret doesn't read back as text:

   ```bash
   security add-generic-password -U -a "$USER" -s app-store-connect-key -w "$(base64 -i ~/Downloads/AuthKey_XXXXXXXXXX.p8)"
   ```

3. Set `appStoreConnect.keyId` and `appStoreConnect.issuerId` in `config.json`, deploy once, then delete the `.p8`.

The script writes the key to a private temporary folder for the build and deletes it afterwards.

### Over SSH

Signing needs the login keychain, which is only unlocked in the Mac's own session, so the script refuses to run over SSH and prints two ways around it.

## Project structure

```
scripts/deploy-ios.sh    build and install one app
Sources/Redeploy         the menu bar app
Sources/RedeployCore     parsing, saved state and date rules, without UI
Tests                    RedeployCore, and deploy-ios.sh run against stub tools
build.sh                 build, sign and install the menu bar app
```

Files outside the repo:

| Path | What |
|------|------|
| `~/Library/Application Support/Redeploy/installed/` | profile and record of each install |
| `~/Library/Application Support/Redeploy/state.json` | skipped apps, last failures, last phone readings |
| `~/Library/Logs/Redeploy/` | deploy logs from the menu bar app, last 10 per app, and copied crash reports |
