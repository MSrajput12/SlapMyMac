# Publishing on GitHub

## One-time setup
1. Create an empty repository on github.com (for example `SlapMyMac`).
2. In this folder:
   ```bash
   git init -b main
   git add .
   git commit -m "Slap My Mac 1.2.1"
   git remote add origin https://github.com/<you>/SlapMyMac.git
   git push -u origin main
   ```
3. The **Actions** tab builds a DMG on every push; download it under the run's **Artifacts**.

## Release for others to download
```bash
git tag v1.2.1
git push origin v1.2.1
```
After a few minutes the **Releases** page has `SlapMyMac-1.2.1.dmg`. Link people there.

## What people will see
The DMG is signed only with a local (ad-hoc) signature, not notarised, so macOS warns on first launch.
Tell users to right-click → Open, or run the `xattr` command from the README. Removing the warning needs
a paid Apple Developer account (Developer ID signing and notarisation). Not done here.

The workflow has not been run yet; the first run may need fixes, so check the log if it fails.
The app uses an undocumented motion sensor interface; say so in the release notes.
