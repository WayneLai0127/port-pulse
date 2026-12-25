<img src="port-pulse/Assets.xcassets/AppIcon.appiconset/icon-128@2x.png" width="96" alt="">

# Port Pulse

A macOS menu bar app that shows whether something is listening on a port, what it is, and how long it has been running.

Local servers are easy to start and easy to forget, and a forgotten one keeps draining the battery. Port Pulse shows them, and stops the ones you no longer need.

<img src="assets/menu.png" width="320" alt="The Port Pulse menu: port 38200 is running, with its process and a Stop button, and a list of other ports in use">

## What it does

- **Watches one port.** The menu bar item shows at a glance whether something listens on it, nothing does, or it could not be checked.
- **Shows who uses it:** the process, its folder, and how long it has been up.
- **Stops it.** Port Pulse asks first, and lets the process shut down cleanly. If it does not stop, you can force it. It refuses to stop parts of macOS, SSH tunnels, and ports published by a container.
- **Lists the other ports in use.** A server that has been up for 8 hours is marked in orange. Click a port to watch it, pin the ones you care about, and hide the ones you don't.
- **Opens at login,** if you want it to.

Port Pulse asks macOS who is listening. It never connects to your servers, and it makes no network connections of its own.

## Install

Port Pulse needs macOS 14 or later, on Apple silicon or Intel.

1. Download the zip from the [latest release](https://github.com/WayneLai0127/port-pulse/releases), unpack it, and move the app to Applications. If there is no release yet, [build it yourself](#build-it-yourself).
2. Open it. macOS refuses the first time, because the app is not notarized by Apple, which needs a paid developer account.
   - On macOS 15 or later, go to **System Settings › Privacy & Security**, scroll down, and click **Open Anyway**.
   - On macOS 14, right-click the app, choose **Open**, and click **Open** again.

To check the download, get the `.sha256` file too and run `shasum -a 256 -c Port-Pulse-*.zip.sha256` in the same folder.

## Good to know

- It only sees your own processes. A port used by root or another user looks free.
- It looks at TCP ports only.
- It does not run in the App Sandbox, because an app in the sandbox can neither see nor stop other processes.

## Build it yourself

You need Xcode 26 or later.

```bash
git clone https://github.com/WayneLai0127/port-pulse.git
cd port-pulse
open port-pulse.xcodeproj
```

Then press Run. "Open at login" is switched off in Debug builds.

| Script | What it does |
| --- | --- |
| `scripts/test` | Runs all tests. |
| `scripts/build-release 1.2.3 out` | Builds, checks and zips a release for both kinds of Mac. |
| `scripts/smoke-test out/Port-Pulse-1.2.3.zip` | Unpacks that zip and checks that the app starts. |
| `scripts/record-evidence` | Plays a scenario in a Debug build and records only the app's own windows. |
| `scripts/make-icon.swift` | Draws the app icon. |

## Contributing

Issues and pull requests are welcome. A pull request that changes what the app does should include a recording made with `scripts/record-evidence`.

To release, push a tag like `v1.2.3`. GitHub builds it and prepares a draft release to publish by hand.

## License

[MIT](LICENSE)
