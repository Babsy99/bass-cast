# Install and pair (free, no paid developer account)

You need: a Mac with **Xcode 16.4 or newer** (free from the Mac App Store), an iPhone on **iOS 18 or newer** (built for iPhone 17 Pro Max, works on any iPhone with a Taptic Engine), a USB-C cable, and both devices on the same Wi-Fi.

## 1. Mac game: Bass Cast Lake

Either download the CI build or build it yourself.

**CI build:** open the PR's latest `native` workflow run, download the `BassCastLake-macOS-universal` artifact, unzip it twice (GitHub wraps the zip in a zip), then:

```sh
cd ~/Downloads
ditto -x -k BassCastLake-macOS-universal.zip /Applications
xattr -dr com.apple.quarantine "/Applications/Bass Cast Lake.app"
open "/Applications/Bass Cast Lake.app"
```

The app is ad-hoc signed, not notarized, which is why the `xattr` line is needed. The first time it runs, macOS asks to allow local network access: click **Allow** (the phone can't find the Mac otherwise).

**Build it yourself:** see step 2; pick the `BassCastLake` scheme and "My Mac", then Run.

## 2. Generate the Xcode project

```sh
brew install xcodegen          # free; skip if you have it
git clone https://github.com/Babsy99/bass-cast.git
cd bass-cast && git checkout native-phone-as-pole
cd native && xcodegen generate
open BassCast.xcodeproj
```

## 3. iPhone rod: Bass Cast Rod (Personal Team)

1. Xcode > Settings > Accounts > **+** > Apple ID, sign in with your normal Apple ID. That creates a free "Personal Team".
2. Select the **BassCast** project in the left sidebar, then **Build Settings**, search for `BASSCAST_BUNDLE_PREFIX` and change `com.example.basscast` to something unique to you, for example `com.yourname.basscast` (Apple rejects bundle IDs that someone else already registered).
3. Select the **BassCastRod** target > **Signing & Capabilities**: tick "Automatically manage signing" and set **Team** to your Personal Team.
4. Plug in the iPhone, unlock it, and tap **Trust** on the phone. On iOS 16+ you also need **Settings > Privacy & Security > Developer Mode > On** (the phone restarts).
5. In Xcode pick the **BassCastRod** scheme and your iPhone as the destination, then press **Run**.
6. The first launch fails with "Untrusted Developer". On the iPhone go to **Settings > General > VPN & Device Management**, tap your Apple ID under Developer App, then **Trust**. Run again from Xcode.
7. Allow **Motion & Fitness** and **Local Network** when the app asks.

Free Personal Team apps expire after **7 days**. When it stops opening, plug in and press Run in Xcode again.

## 4. Pair and play

1. Open Bass Cast Lake on the Mac. The top-left panel says "Waiting for the rod".
2. Open Bass Cast Rod on the iPhone. It finds the Mac over Bonjour (`_basscast._udp`) and the dot turns green; the Mac shows "iPhone rod" and the latency (median and p95, one-way = RTT/2).
3. Hold the phone like a rod handle: portrait, screen facing you, top of the phone = rod tip.
4. **Cast:** hold the orange BAIL button, swing the phone back over your shoulder, flick it forward and let go of the button at the end of the flick. Harder flick = longer cast; where the phone points when you let go is where it lands.
5. **Retrieve:** swipe on the crank pad. Faster swipes = faster crank. Tilt the phone down for a deeper lure.
6. **Bite:** you feel a double tap. Jerk the phone up hard within about 1.4 s to set the hook (sharp buzz).
7. **Fight:** keep the rod high, crank when the pulses slow down, stop when they race (that's the load reaching your drag). Too tight a drag with the rod pointed at the fish breaks the line; slack line lets it throw the hook.
8. Land it: the weight goes to the livewell.
9. Press **L** on the Mac (or the Export button) to save a latency JSON to `~/Documents/BassCast/`.

**No phone?** The Mac plays with the keyboard: Space hold/release = bail + swing / flick, arrows aim and raise the rod, R/E crank, J sets the hook, [ and ] change the drag, W/A/S/D drive the trolling motor.

## Cable fallback

USB networking from an iPhone to a Mac is not a plain socket, so this cut does not tunnel over the Lightning/USB-C link directly. What works today with a cable: turn on **Personal Hotspot** on the iPhone and plug it into the Mac (the Mac gets an "iPhone USB" network). Then either Bonjour finds the Mac on that link, or type the Mac's IP for that interface into the rod app's "Mac IP" box and tap Connect (the Mac listens on UDP port 47474). A proper usbmuxd tunnel is the next step if Wi-Fi latency is not good enough.
