# iOS-App-Deploy

Builds my iOS apps and installs them on my iPhone over Wi-Fi or USB, or from anywhere through a link. There is one command, `ios-deploy`, used from a terminal, by Claude (through its `deploy` skill), and by the menu bar app "iOS App Deploy".

## Quick start

Needs Xcode. Apps with a `project.yml` also need `xcodegen`. Battery and installed-profile details need `uv tool install pymobiledevice3`.

```bash
mkdir -p ~/.config/ios-deploy && cp config.example.json ~/.config/ios-deploy/config.json
                          # then set the phone's UDID (xcrun devicectl list devices) and the apps
./build.sh                # build and install the menu bar app and ios-deploy
ios-deploy doctor         # check the phone, signing, Apple account and tools
ios-deploy run trace      # deploy one app
swift build && swift test # the tests run the built ios-deploy
```

## Commands

| Command | What it does |
|---------|--------------|
| `ios-deploy run APP` | Build and install. `--launch` opens the app, `--remote` prints an install link instead, `--source PATH` builds another checkout such as a git worktree, `--debug` and `--clean` do what they say |
| `ios-deploy status [APP]` | Installed version, commits not deployed yet, last run |
| `ios-deploy log APP` | Errors of the last run, or the whole build log with `--full` |
| `ios-deploy crashes APP` | List crash reports on the phone and copy the newest |
| `ios-deploy doctor` | Check everything a deploy needs |

All take `--json`. Exit code 0 means it worked. A failure has a `kind`, listed in `DeployFailure.swift`.

## How it works

A deploy finds the phone, builds, installs and, if asked, launches. It builds whatever is checked out, including uncommitted changes. If there's a `project.yml` next to the Xcode project, it runs `xcodegen` first. The build number is the repo's commit count.

Every deploy saves a `run.json` at each step, next to its build log. The menu bar app starts deploys by running `ios-deploy` and shows whatever those files say, so deploys from a terminal or from Claude appear in it live. A second deploy of the same app waits for the first.

### Remote deploys

`ios-deploy run APP --remote` is for when the phone isn't on the same network as the Mac. The build is the same. Instead of installing it, `ios-deploy` serves it over [Tailscale](https://tailscale.com) and prints a link. Open the link on the phone and tap Install. Brave may say the address is invalid, but the install still goes ahead.

The command keeps running until the phone has downloaded the app, plus a minute for the last of it to arrive. It gives up after 30 minutes. Until it ends, other deploys of the same app wait. The run is then recorded as installed, though only the download is certain: iOS doesn't report back.

Setup, once:

1. Install Tailscale on the Mac and the phone, and sign in to the same account on both.
2. In Tailscale's settings on the Mac, install the command-line tool.
3. Turn on HTTPS Certificates in the [Tailscale admin console](https://login.tailscale.com/admin/dns). This puts the Mac's Tailscale name in a public certificate log.
4. Run `ios-deploy doctor`, which should show the Mac's Tailscale name.

The Mac has to be awake with Tailscale connected, and so does the phone. A deploy keeps an idle Mac awake, but not one with its lid closed.

### Menu bar app

- **Deploy All** deploys every ticked app at once.
- **Refresh** rereads the phone, its battery and its crash reports. It never deploys.
- **A blue label** on an app means the repo's committed files differ from what's installed. Uncommitted changes don't count.
- **An orange expiry date** means 30 days or fewer are left. The menu bar icon changes too.
- **The footer** shows the menu bar app's own version and the commit it was built from.

Battery and installed profiles are only readable over Wi-Fi while "Show this iPhone when on Wi-Fi" is ticked in Finder, and not always then. The last good battery reading is shown with its time.

## Expiry

An installed app is signed with a provisioning profile and a certificate, each valid for a year. The date shown is whichever ends first.

Xcode keeps using a profile until it expires. With an App Store Connect key set up, a deploy replaces a profile that has 30 days or fewer left. The certificate has to be replaced by hand, in Xcode under Settings > Accounts, and then every app deployed again.

## Configuration

`~/.config/ios-deploy/config.json`:

| Field | What |
|-------|------|
| `device` | name and UDID of the phone, the only one ever deployed to |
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

3. Set `appStoreConnect.keyId` and `appStoreConnect.issuerId` in the config, deploy once, then delete the `.p8`.

The key is written to a private temporary folder for the build and deleted afterwards.

### Over SSH

Signing needs the login keychain, which macOS only unlocks in the Mac's own session. Over SSH, first run `security unlock-keychain ~/Library/Keychains/login.keychain-db`.

## Project structure

```
Sources/DeployKit     everything without UI: the deploy steps, run history, reading the phone, remote installs
Sources/ios-deploy    the command, one file per subcommand
Sources/MenuBarApp    the menu bar app
Tests                 DeployKit, and the real ios-deploy run against stub tools
```

Start with `Deployer.swift`, which holds the steps in order. A new kind of failure goes in `DeployFailure.swift`, a new row in the matching file under `MenuBarApp/Views`.

Files outside the repo, under `~/Library/Application Support/ios-deploy/`:

| Path | What |
|------|------|
| `runs/<app>/<time>/` | `run.json`, `build.log` and the app icon of the last 10 deploys, and of the last one that installed |
| `phone.json` | last battery, profile and crash readings |
| `crashes/` | crash reports copied off the phone |
