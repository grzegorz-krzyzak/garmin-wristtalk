# WristTalk - voice assistant for Home Assistant on your Garmin watch

A Connect IQ app: press START, say a command, see it and the reply as chat bubbles and hear the
reply from the watch speaker. The command goes to an Assist pipeline of your Home Assistant through
the **WristTalk integration** ([ha-wristtalk](https://github.com/grzegorz-krzyzak/ha-wristtalk)),
which has to be installed first. The middle number of the version is the protocol the app and the
integration speak: the app 1.7.x needs the integration 1.7.0 or newer.

**Demo video** (1:13):

[![WristTalk - voice assistant for Home Assistant on your Garmin watch (fēnix 8 demo)](https://i.ytimg.com/vi/AdsfpHO5YB4/maxresdefault.jpg)](https://youtu.be/AdsfpHO5YB4)

**A personal, non-commercial hobby project by a private individual.** Not affiliated with or endorsed by
the Open Home Foundation, Home Assistant or Garmin.
Requires a Home Assistant server reachable over HTTPS with a trusted certificate (for example Home
Assistant Link) - the watch reaches it through the phone.

For Garmin watches with a microphone and a speaker for apps (Connect IQ API 6.0 or newer). The
store page lists the watches it installs on. Every watch in the list was tested on a real one - by me or by
a user - or has the same hardware and screen as one that was.
Not sure about your watch, or it is not on the list? Try [WristTalk Checker](https://apps.garmin.com/apps/6a4e1490-8c7e-463a-93f1-5cbbcb0770bc) - a free one-minute check whether your watch can run WristTalk.

## Use

1. In Home Assistant: WristTalk -> **Add watch**. Set the Home Assistant address it shows in the app's
   settings in the Connect IQ app on the phone.
2. Open WristTalk on the watch: it shows a pairing code. Type it in Home Assistant.
3. Open the app from the glance list (DOWN, START), or hold WristTalk on a watch face that shows it
   (Face It, Connect IQ faces that take other apps' complications), and speak. START ends the command
   early, BACK cancels, UP/DOWN scroll the conversation, hold UP opens the menu (text only, reply volume,
   vibration, pair again, the version).

The watch can do everything you exposed to Assist in Home Assistant, also over the internet: turn on
the watch's passcode, and delete a lost watch in Home Assistant (its key stops working at once).

Settings in the Connect IQ app: Home Assistant address, listen as soon as it opens, after a reply (wait
for START / keep listening), close when idle, the watch face text (up to 12 characters; empty:
the icon alone), and a link to the help page.

The conversation language (speech-to-text, agent, voice) is the one of the Assist pipeline chosen
for the watch in Home Assistant; the watch language sets only the app's own texts (English and
Polish).

## Data

- **What the watch sends:** when pairing, the watch's unique identifier, its model name and the app's
  version; with every command, the recording of your voice (only after you press START) and the
  watch's key; with every request, the app's version and protocol number.
- **Where:** only to your own Home Assistant, at the address you set, through Garmin Connect on your
  phone. Nothing goes to the developer or anyone else.
- **What stays on the watch:** the key, the address it belongs to, a pairing in progress, the
  settings, and a random identifier if the watch gives the app none. Recordings and replies are not stored: the conversation on screen goes when the app closes.

## Build

Requirements: Connect IQ SDK 9.3 or newer, a developer key (`~/.connectiq/developer_key.der`, or
`CIQ_KEY`), Java for the SDK tools. `tools/build.sh` is written for macOS (the SDK's paths there, `open`
for the simulator); on another system run the same `monkeyc` / `monkeydo` commands it shows (after writing
`source-version/Version.mc` as it does: the version is not in the code).

```sh
tools/build.sh dev      # simulator build (bin/wristtalk.prg)
tools/build.sh run      # dev build, started in the simulator
tools/build.sh test     # unit tests (Run No Evil) in the simulator
tools/build.sh release  # no debug information, bin/wristtalk.iq
```

The release's id, version and watches are in `flavors/release/`; the build makes its manifest and version in
`bin/release/` (`manifest.xml` itself has no version).

For the simulator, put your Home Assistant address in `.dev-house-url` (ignored by git): the dev build uses
it as the default. The dev build closes after 5 minutes without input; started with
`tools/build.sh start`, what the simulator prints goes to `bin/simulator.log`.

## Layout

- `source/logic` - the conversation: states, timers, decisions; no drawing and no requests of its own
  (it asks the view to redraw, the app to close, and the client in `source/net` to send).
- `source/net` - the WristTalk protocol client.
- `source/device` - microphone, speaker, vibration, what the watch can do.
- `source/ui` - views and drawing.
- `source-release`, `source-dev` (generated) - build profiles; `source-version` (generated) - the version.
- `tests` - unit tests of the logic with fake connection, microphone and speaker.

## Contact & support

- **Something not working?** [Report it on GitHub](https://github.com/grzegorz-krzyzak/ha-wristtalk/issues) - one place for the watch app and the integration. Do not paste your Home Assistant address.
- **No GitHub account, a question or an idea?** Write to [wristtalk.app@gmail.com](mailto:wristtalk.app@gmail.com).
- **WristTalk is free.** If it is useful to you, you can support it on [GitHub Sponsors](https://github.com/sponsors/grzegorz-krzyzak).

## Licence

Apache-2.0 - see [LICENSE](LICENSE). The name "WristTalk" and the icon are not covered by the
licence: a modified or republished copy must use its own name and icon.
