# Code Signing Plan

## Overview

To distribute Git TimeMachine to users outside your machine, the app needs to be:
1. **Signed** with a Developer ID certificate
2. **Notarized** by Apple's servers
3. **Stapled** so Gatekeeper can verify offline

This document covers what needs to change, why, and the exact steps.

---

## Distribution Model: Developer ID (not App Store)

The right path is **Developer ID + Notarization**, not the Mac App Store. Reasons:

- The app shells out to `git` as an arbitrary subprocess — fine under Developer ID, but requires explicit entitlements in the App Store sandbox.
- The CLI installer uses `NSAppleScript` with `do shell script ... with administrator privileges` — sandboxed apps can't do this.
- No reason to go through App Store review for a developer tool.

Developer ID allows distributing a signed `.app` (or `.dmg`) as a direct download. Gatekeeper will allow it without warnings once notarized.

---

## Prerequisites

### 1. Apple Developer Program membership
Cost: $99/year. Enrollment: [developer.apple.com/enroll](https://developer.apple.com/enroll). Without this, you can't get a Developer ID certificate.

### 2. Developer ID Application certificate
In Xcode → Settings → Accounts → Manage Certificates → "+" → "Developer ID Application". This installs a certificate + private key into your macOS Keychain. The identity name will be: `Developer ID Application: Your Name (TEAMID)`.

### 3. App-specific password (for notarization)
At [appleid.apple.com](https://appleid.apple.com) → Security → App-Specific Passwords. You'll use this with `notarytool`. Store it in Keychain:
```bash
xcrun notarytool store-credentials "notarytool-profile" \
  --apple-id "you@example.com" \
  --team-id "YOURTEAMID" \
  --password "xxxx-xxxx-xxxx-xxxx"
```

---

## Required Changes

### 1. Fix Bundle ID

`com.git-timemachine` is not valid reverse-domain format and won't be accepted. Change to something like:

```
io.github.bmedina.git-timemachine
```

Edit `Resources/Info.plist`: change `CFBundleIdentifier`.

### 2. Add Entitlements File

Create `Resources/Entitlements.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <!-- Required: NSAppleScript / do shell script with administrator privileges -->
    <key>com.apple.security.automation.apple-events</key>
    <true/>
</dict>
</plist>
```

**Not included (and why):**
- `com.apple.security.app-sandbox` — NOT added. Sandboxing would block arbitrary file reads and subprocess execution. Developer ID doesn't require it.
- `com.apple.security.cs.allow-jit` — not needed (no JIT code)
- `com.apple.security.cs.disable-library-validation` — not needed (no dynamic plugins)

The `com.apple.security.automation.apple-events` entitlement is needed because the CLI installer uses `NSAppleScript` to run `do shell script ... with administrator privileges`. Under Hardened Runtime, Apple Events sent by `NSAppleScript` are gated by this entitlement.

### 3. Update Makefile

Add `sign`, `notarize`, and `release` targets:

```makefile
BUNDLE     = build/GitTimeMachine.app
BUNDLE_ZIP = build/GitTimeMachine.zip
DMG        = build/GitTimeMachine.dmg
IDENTITY   = Developer ID Application: Your Name (TEAMID)
PROFILE    = notarytool-profile
BUNDLE_ID  = io.github.bmedina.git-timemachine
ENTITLEMENTS = Resources/Entitlements.plist

sign: bundle
	codesign --force --deep --options runtime \
	  --entitlements $(ENTITLEMENTS) \
	  --sign "$(IDENTITY)" \
	  --timestamp \
	  $(BUNDLE)
	codesign --verify --deep --strict $(BUNDLE)
	spctl --assess --type execute $(BUNDLE)

notarize: sign
	ditto -c -k --sequesterRsrc --keepParent $(BUNDLE) $(BUNDLE_ZIP)
	xcrun notarytool submit $(BUNDLE_ZIP) \
	  --keychain-profile $(PROFILE) \
	  --wait
	xcrun stapler staple $(BUNDLE)
	rm $(BUNDLE_ZIP)

dmg: notarize
	hdiutil create -volname "Git TimeMachine" \
	  -srcfolder $(BUNDLE) \
	  -ov -format UDZO \
	  $(DMG)
	codesign --sign "$(IDENTITY)" --timestamp $(DMG)
	xcrun notarytool submit $(DMG) \
	  --keychain-profile $(PROFILE) \
	  --wait
	xcrun stapler staple $(DMG)

release: dmg
```

Key flags explained:
- `--options runtime` — enables Hardened Runtime (required for notarization)
- `--deep` — signs nested frameworks/helpers (none here, but harmless)
- `--timestamp` — embeds a secure timestamp from Apple's TSA (required for notarization)
- `--entitlements` — injects our entitlements into the signature
- `--force` — replaces any existing ad-hoc signature

### 4. Add CFBundleVersion to Info.plist

Notarization requires both `CFBundleShortVersionString` and `CFBundleVersion`. Add them to `Resources/Info.plist`:

```xml
<key>CFBundleShortVersionString</key>
<string>1.0</string>
<key>CFBundleVersion</key>
<string>1</string>
```

---

## Full Release Workflow

```bash
# One-time setup
xcrun notarytool store-credentials "notarytool-profile" \
  --apple-id "you@example.com" \
  --team-id "YOURTEAMID" \
  --password "xxxx-xxxx-xxxx-xxxx"

# Each release
make release
# → builds, signs, notarizes, staples, packages DMG

# Verify locally (should say "accepted")
spctl --assess --verbose=4 --type execute build/GitTimeMachine.app
```

The `--wait` flag on `notarytool submit` blocks until Apple's servers finish (usually 1–5 minutes). No manual polling needed.

---

## What Users Experience

- **Without signing + notarization**: Gatekeeper blocks the app with "cannot be opened because it is from an unidentified developer."
- **With Developer ID only** (no notarization): Gatekeeper shows a scary warning dialog that can be bypassed with right-click → Open, but most non-developer users give up.
- **With Developer ID + notarization + staple**: App opens silently. No warnings. Stapling means it works offline too (Gatekeeper doesn't need to phone home).

---

## Distribution Packaging Options

| Method | Effort | Best For |
|--------|--------|----------|
| Direct `.app` download | Low | Developers who know to drag to /Applications |
| `.dmg` with drag-to-Applications | Medium | General users — clearest UX |
| Homebrew cask | Medium | Developers, enables `brew install --cask git-timemachine` |
| Mac App Store | High | Wide non-developer audience (requires sandbox) |

Recommendation: **DMG** as primary distribution + **Homebrew cask** for developer convenience.

### DMG layout
A DMG with a symlink to `/Applications` so users see the drag-drop UX. The `hdiutil` command in the Makefile above creates a simple compressed DMG; for a fancier drag-and-drop layout with background image, look into `create-dmg` (Homebrew: `brew install create-dmg`).

### Homebrew Cask
Once a notarized DMG is published at a stable URL (GitHub Releases works well), create a cask:

```ruby
# Formula/git-timemachine.rb
cask "git-timemachine" do
  version "1.0"
  sha256 "..."  # sha256 of the DMG

  url "https://github.com/bmedina/git-timemachine/releases/download/v#{version}/GitTimeMachine.dmg"
  name "Git TimeMachine"
  desc "Perforce-style timelapse view for git files"
  homepage "https://github.com/bmedina/git-timemachine"

  app "GitTimeMachine.app"

  zap trash: [
    "~/Library/Application Support/git-timemachine",
    "~/Library/Preferences/io.github.bmedina.git-timemachine.plist",
  ]
end
```

---

## Troubleshooting

**"The executable does not have the hardened runtime enabled"**
→ Missing `--options runtime` in `codesign` invocation.

**"The signature does not include a secure timestamp"**
→ Missing `--timestamp`. Requires internet access during signing.

**Notarization fails with "Invalid entitlements"**
→ Check the entitlements plist is well-formed XML. Run `plutil -lint Resources/Entitlements.plist`.

**`spctl --assess` says "rejected"**
→ Notarization didn't complete or staple failed. Re-run `xcrun stapler staple`.

**NSAppleScript crashes / authorization fails at runtime**
→ The `com.apple.security.automation.apple-events` entitlement is missing or wasn't included in the codesign command.

---

## Summary of Files to Change

| File | Change |
|------|--------|
| `Resources/Info.plist` | Fix `CFBundleIdentifier`, add version keys |
| `Resources/Entitlements.plist` | Create new — one entitlement for Apple Events |
| `Makefile` | Add `sign`, `notarize`, `dmg`, `release` targets |
| `architecture.md` | Update distribution section |
