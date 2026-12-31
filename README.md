# App Volume

A small macOS app that sets the volume of each app separately, or mutes it.

- Apps playing sound are listed first, then your other open apps.
- An app's helper processes count as part of the app, so muting Edge or Chrome mutes all of it.
- Your volumes and mutes are saved and applied again when an app restarts.
- No audio driver. Quit App Volume and every app goes back to normal.

## Install

Needs an Apple silicon Mac with macOS 14.4 or later.

```bash
curl -fsSL https://raw.githubusercontent.com/abd5514/app-volume/main/install.sh | bash
```

macOS asks for permission to record system audio. App Volume needs it to receive an app's sound and play it back at the volume you chose. It doesn't record, save or send any audio.

The app is not notarized by Apple. If you would rather not run a prebuilt copy, build it yourself.

## Build from source

Needs Xcode or its command line tools.

```bash
git clone https://github.com/abd5514/app-volume.git && cd app-volume && ./build.sh
```

The app is created at `build/App Volume.app`. macOS may ask for the audio permission again after a rebuild.

## Limits

- It can lower an app's volume, not raise it above 100%.
- Controlled apps play through the Mac's default output device.
- It doesn't touch microphones: muting a call app stops you hearing the call, not the call hearing you.
- It uses one private macOS call to match helpers that live outside their app, such as Safari's.

## Uninstall

Turn off **Open at login** if you use it, quit App Volume, then move it from Applications to the Trash.

## License

[MIT](LICENSE)
