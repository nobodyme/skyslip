# Releases

Every merge to `main` publishes a new [GitHub Release](https://github.com/nobodyme/skyslip/releases) with the app attached. Nothing is done by hand: no tags to push, no version to edit.

## What happens on a merge

`.github/workflows/release.yml` runs on each push to `main`:

1. Runs the tests (`swift test`). A failing test stops the release.
2. Works out the next version (`scripts/next-version.sh`).
3. Builds the universal app (`scripts/bundle.sh`) with that version stamped into its `Info.plist`. The build number (`CFBundleVersion`) is the workflow's run number.
4. Signs and notarizes it, if the signing secrets are set (see below).
5. Packs it two ways: a disk image (`scripts/dmg.sh`) that people open and drag onto the Applications link inside, and a zip. The disk image is mounted and the app inside checked before it ships. With the signing secrets set, the disk image is signed and notarized too.
6. Creates the tag `vX.Y.Z` and a release with four files: `SkySlip-X.Y.Z.dmg`, `SkySlip-X.Y.Z.zip` and a `.sha256` checksum for each.

A push that only changes Markdown files, `docs/`, `LICENSE*` or `.gitignore` does not release. To release `main` anyway, run the **Release** workflow by hand from the Actions tab.

Releases run one at a time. If two merges land close together, the second waits for the first.

Pull requests run `.github/workflows/ci.yml` instead: build, test, bundle and pack the disk image, with no release.

## How the version is chosen

Versions are `MAJOR.MINOR.PATCH`, tagged `vX.Y.Z`. The first release is `v0.1.0`.

After that, the latest tag is bumped according to the commit titles since it:

| The commit title contains | Bump  | Example            |
| ------------------------- | ----- | ------------------ |
| nothing special           | patch | `0.3.1` → `0.3.2`  |
| `[minor]` or `#minor`     | minor | `0.3.1` → `0.4.0`  |
| `[major]` or `#major`     | major | `0.3.1` → `1.0.0`  |

PRs are squash-merged, so the commit title is the PR title. To force a minor or major release, put the marker in the PR title, for example `Add a settings pane [minor]`. Upper or lower case both work. Commit bodies are ignored so mentioning `[major]` or `[minor]` in a PR description cannot trigger an accidental bump.

If several commits are released together, the strongest marker among them wins.

To check what the next version would be, from a clone with tags fetched:

```sh
scripts/next-version.sh
```

## Signing and notarization

Without any setup, releases are ad-hoc signed. They work, but macOS blocks them on first open and the release notes tell people how to get past that.

To ship builds that open normally, add these five repository secrets (Settings › Secrets and variables › Actions). They need a paid Apple Developer account. All five must be set; if only some are, the release is ad-hoc signed and the run shows a warning.

| Secret                      | What it is                                                                                              |
| --------------------------- | ------------------------------------------------------------------------------------------------------- |
| `DEVELOPER_ID_P12_BASE64`   | Your **Developer ID Application** certificate and its private key, exported as `.p12`, then base64 encoded |
| `DEVELOPER_ID_P12_PASSWORD` | The password you chose when exporting the `.p12`                                                        |
| `APPLE_ID`                  | The Apple ID email of the developer account                                                             |
| `APPLE_TEAM_ID`             | The 10-character Team ID, from developer.apple.com › Membership                                         |
| `APPLE_APP_PASSWORD`        | An app-specific password for that Apple ID, made at account.apple.com › Sign-In and Security            |

To make the first one: in Keychain Access, find "Developer ID Application: …" under My Certificates, expand it, select the certificate and its key, export as `.p12`, then:

```sh
base64 -i DeveloperID.p12 | pbcopy
```

With the secrets set, the workflow imports the certificate into a temporary keychain and signs the app with it. `scripts/notarize.sh` sends the app to Apple with `xcrun notarytool submit --wait` and staples the ticket with `xcrun stapler staple`. The disk image is then built from the stapled app, signed, and notarized and stapled the same way, so both the image and the app inside it open without a warning, even offline. The keychain is deleted when the job ends.

Notarizing twice adds a few minutes to a signed release. Ad-hoc releases leave the disk image unsigned: an ad-hoc signature on it wouldn't get it past Gatekeeper, so it relies on the app's own signature.

## Installing from a release

1. Download `SkySlip-X.Y.Z.dmg` from the [latest release](https://github.com/nobodyme/skyslip/releases/latest).
2. Open it and drag `SkySlip` onto `Applications`. (Or download the zip, unzip it and move `SkySlip.app` to Applications.)
3. Open it. Needs macOS 14 or later, on Apple silicon or Intel.

If the release notes say the build is not notarized, macOS refuses the first time. Open **System Settings › Privacy & Security**, scroll to Security and click **Open Anyway**. On macOS 14 you can instead right-click the app and choose **Open**.

To check the download against its checksum, put it and its `.sha256` file in one folder and run:

```sh
shasum -a 256 -c SkySlip-X.Y.Z.dmg.sha256
```

## Building a release locally

```sh
scripts/bundle.sh                                  # version 0.1.0, build 1, from Support/Info.plist
VERSION=0.3.1 BUILD_NUMBER=42 scripts/bundle.sh    # stamp a version
SIGN_IDENTITY="Developer ID Application: …" scripts/bundle.sh
scripts/dmg.sh                                     # build/SkySlip.dmg from build/SkySlip.app
```
