# FF-IPA Kit — Free Fire iOS mod harness

A floating in-game toggle menu, on-device il2cpp class dumper, Frida recon script, and IPA injection helper for Free Fire (`com.dts.freefireth`) / Free Fire MAX (`com.dts.freefiremax`) on arm64 iOS.

## Read this first

- **No signed IPA is included.** iOS only installs Apple-signed apps, I don't have Free Fire's binary, an Apple signing cert, or a Mac here, and a prefix of a build is not something I can test. You build/sign on your machine with your own copy of the app.
- **The menu is complete; the two cheat effects are not.** "Location" and "Instant Headshot" switches are wired to state flags in `FFGame.mm`, and the kit gives you the dumper + probe to find the right classes for your exact game build. Real offsets and class names change every Free Fire update and have to come from your own dump (Step 4). Treat any "one-click instant headshot IPA" for sale or download as fake — in Free Fire, movement, hit registration, damage and currency are validated server-side by Garena.
- **Ban risk:** modified clients get accounts and devices banned. Use a spare account, and dump/decrypt only your own copy of the app.

## What is in the kit

```
ff-ipa-kit/
├─ tweak/
│  ├─ Makefile            Theos library build -> FFHack.dylib (no Substrate dependency)
│  ├─ FFMenu.h / FFMenu.m  floating FF button + draggable/collapsible panel + dump button
│  └─ FFGame.h / FFGame.mm Mach-O loader, il2cpp resolver, class/field/method dumper, toggle state
├─ frida/
│  └─ scan.js             lists matching il2cpp classes/methods with MethodInfo + native entry addresses
├─ scripts/
│  └─ patch_ipa.py        injects FFHack.dylib into a decrypted IPA and exposes Documents/ in Files
└─ .github/workflows/
   └─ build.yml           cloud build on GitHub Actions -> FFHack-dylib artifact (no local toolchain)
```

## Requirements

- **Build:** macOS, Linux, or WSL with [Theos](https://theos.dev/docs/installation) installed and `$THEOS` exported. (No iOS toolchain on plain Windows — use WSL.)
- **Install:** Sideloadly/AltStore with an Apple ID (Windows/macOS), or TrollStore + TrollFools on an iOS version that supports them.
- **Decrypted Free Fire IPA** (only needed for the Sideloadly / offline-patch routes): dump it from your own device with `bagbak com.dts.freefireth` on a jailbroken device or `frida-ios-dump`.
- **Python 3 + `lief`** only if you use `scripts/patch_ipa.py`.
- **Frida** (optional, Step 4): jailbroken device with `frida-server`.

## Step 1 — Build the dylib

```bash
cd tweak
make clean
make
find .theos -name 'FFHack.dylib'
```

The output is a plain arm64 dylib with no Substrate/MSHook dependency, so it loads in both jailbroken and non-jailbroken injected apps. It targets iOS 14.0+.

**No Mac/WSL?** Push the contents of `ff-ipa-kit/` to a GitHub repo. The included workflow (`.github/workflows/build.yml`) installs Theos on an Ubuntu runner, builds `FFHack.dylib`, and uploads it as the `FFHack-dylib` artifact (Actions tab → latest run → Artifacts).

## Step 2 — Install

### Route A — Sideloadly with tweak injection (Windows/macOS)

1. Open Sideloadly → choose your decrypted Free Fire IPA → enter your Apple ID.
2. Under **Tweak Injection**, add the built `FFHack.dylib`.
3. Start. Sideloadly injects the load command, re-signs with your Apple ID, and installs.
4. On device: Settings → General → VPN & Device Management → trust your developer cert, then launch Free Fire. Free-account signatures expire after 7 days.

### Route B — TrollStore + TrollFools (easiest, only on supported iOS versions)

1. Install TrollStore and TrollFools.
2. In TrollFools pick Free Fire as the target app and add `FFHack.dylib` as the tweak.
3. Relaunch the game. No decrypted IPA or signing needed on this route.

### Route C — ESign (on-device signing, no PC)

ESign signs and installs IPAs on the phone; it cannot compile the dylib or decrypt Free Fire, so you still need a built `FFHack.dylib` (Step 1 or the GitHub workflow) and an already-decrypted Free Fire IPA.

1. Add a working certificate in ESign (证书). Shared certificates get revoked often — if signing/install fails or the app won't open, switch to another certificate.
2. Import the decrypted Free Fire IPA and `FFHack.dylib` into ESign (Files app → Share → ESign, or ESign's file import).
3. In the sign list, pick the Free Fire IPA → Sign (签名). Open the injection options (注入 / 注入dylib / Inject dylib; in some versions under signing settings / 更多设置), add `FFHack.dylib`, then sign and install.
4. If your ESign build has no dylib injection option, patch the IPA on a PC with `scripts/patch_ipa.py` (Route D) and sign the patched IPA in ESign without injection.
5. Uninstall the App Store Free Fire first if it conflicts (same bundle ID `com.dts.freefireth`). Trust the certificate in Settings → General → VPN & Device Management.
6. Launch the game → FF button → Dump il2cpp classes → share/save the dump to Files and send it to your PC.

### Route D — Inject offline, then sign

```bash
python -m pip install lief
python scripts/patch_ipa.py freefire-decrypted.ipa /path/to/FFHack.dylib freefire-hack-unsigned.ipa
```

`patch_ipa.py` copies the dylib into `Payload/*.app/Frameworks/`, adds the `@executable_path/Frameworks/FFHack.dylib` load command to every arch slice with LIEF, and sets `UIFileSharingEnabled` / `LSSupportsOpeningDocumentsInPlace` so the dump file appears in the Files app. Then sign the unsigned IPA:

- Sideloadly (iOS IPA field, no tweak injection), or
- `zsign -k cert.p12 -p certpass -m profile.mobileprovision -o freefire-hack-signed.ipa freefire-hack-unsigned.ipa`

## Step 3 — Use it in game

After launch a small round **FF** button sits top-left. Drag it anywhere; tap it to open the panel.

| Control | What it does |
| --- | --- |
| **Location** switch | Calls `FFGameSetLocationEnabled(YES/NO)` |
| **Instant Headshot** switch | Calls `FFGameSetHeadshotEnabled(YES/NO)` |
| **Dump il2cpp classes** | Background thread dumps every class, field (with offset) and method (with argc) to `Documents/ff_il2cpp_dump.txt`; share sheet opens when done |

At this stage the switches only store flags, readable back via `FFGameLocationEnabled()` / `FFGameHeadshotEnabled()` and visible in Console as `[FFHack] location=1` etc. The dump is usually 30–150 MB and takes a few seconds to a minute; run it in the lobby, not mid-match.

## Step 4 — Wire real cheats to the switches

1. Dump, then move `ff_il2cpp_dump.txt` to your PC (share sheet, or Files app on the patched IPA).
2. Find candidates:

```bash
grep -nE "^class .*\.(Player|LocalPlayer|Weapon|Camera|GameFacade|Hit|Damage)" ff_il2cpp_dump.txt
grep -nE "  (method|field) .*(TakeDamage|Head|Aim|Fire|Shoot|WorldToScreen|Position|Health|Die|Team|Enemy)" ff_il2cpp_dump.txt
```

3. Probe live with Frida (edit `KEYWORD` at the top of `frida/scan.js`):

```bash
frida -U -f com.dts.freefireth -l frida/scan.js
```

It prints each matching class, its fields with offsets, and each method with its `MethodInfo*` and native entry pointer (`fn=...`, read from the first pointer of `MethodInfo` — verify the first field layout with Il2CppDumper if your Unity version differs).

4. Hook a found entry to test the effect:

```js
const target = ptr('0x...'); // fn= from scan.js
Interceptor.attach(target, {
  onEnter(args) {
    // args[0] = this, args[1..] = parameters
  },
  onLeave(retval) {
    // retval.replace(ptr(1));
  }
});
```

5. Move what works into the dylib: add a new `.mm` to `FFHack_FILES` in the Makefile, implement it, and call it from the `FFGameSetLocationEnabled` / `FFGameSetHeadshotEnabled` functions in `FFGame.mm`. Use the `il2cpp_*` resolver already in `FFGame.mm` (or `Dobby` for inline hooks) and rebuild/re-inject.

What tends to work vs not:

- **Aim assist / headshot:** client-side aiming (rotating the camera or rewriting the shot direction toward an enemy head bone before firing) sometimes works because aim input is client-side. Damage multipliers and hit validation are server-side.
- **Location:** reading enemy positions and drawing them in the overlay is client-side (works as ESP if the classes are found). Writing your own position to teleport is usually rubber-banded and flagged.
- **Diamonds / unlimited anything:** server-side. Not reachable from this dylib.
