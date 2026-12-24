# iOS app

The app embeds the same core as the Linux daemon: same folders, same pairing, same encryption
(`docs/DECISIONS.md` D69).

It synchronizes **while it is open**. Closed, it finishes what is under way, for some twenty seconds
at most, then stops: iOS promises no regular wake-up to an application. The phone stays awake while
files move, for a long first exchange.

## Build and install

You need a Mac with Xcode, Go, and `gomobile` and `gobind` at the version of `go.mod`. iOS 17 or
later.

```sh
make ios-framework       # the Go core: ios/Frameworks/Core.xcframework
make ios-test            # the same, then the tests, on the simulator "iPhone 17"
open ios/App.xcodeproj
```

The simulator needs no signature. An iPhone does: say whose in `ios/Signing.xcconfig`, which git
ignores, then run the project from Xcode.

```
DEVELOPMENT_TEAM = ABCDE12345
APP_ID = org.example.hlekkr
```

`APP_ID` is for who is not the author: Apple gives an identifier to a single account.

A daemon on the same Mac already holds port 22100, which the simulator shares.

## Use

- **First use**: the name of the phone, which iOS does not tell.
- **Pairing**: **Ajouter un appareil** (Add a device), then scan the other device's code, paste it, or
  show one. iOS asks for the camera, and for the local network: without the second, only a hub can
  be reached.
- **Folders**: accepted or created here, they are in Files, under **Sur mon iPhone** (On my iPhone) ›
  Hlekkr, where other applications open them. Deleting the application deletes them from the phone,
  not from the other devices.
- **Synchronize now**: pull the home screen down.

## Not there yet

- the photo backup, and any exchange while the application is closed;
- the recovery sheet and the restore: another device does them;
- a folder kept elsewhere than in the application.
