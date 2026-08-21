# KnockControl

KnockControl is an iOS jailbreak tweak that brings convenient tap-to-wake/sleep and swipe-to-unlock enhancements to your device. It combines the functionalities of KnockOn (Double tap to wake) and KnockOff (Double tap to lock).

## Features
- **KnockOn**: Double tap to wake the screen (disables single tap).
- **Fast Unlock**: Skip the swipe-up gesture upon unlock (goes directly to the homescreen).
- **KnockOff**: Double tap to lock the device on various surfaces:
  - HomeScreen
  - LockScreen
  - StatusBar
  - Done / Add Widgets buttons
- **Extra**: Triple tap to lock, Haptic lock feedback.

## Credits & Acknowledgements
This project was created by reverse engineering, merging, and improving upon an existing tweak:
- **DoubleTapToLock** by [Luca Geek (@CydiaGeek)](https://twitter.com/CydiaGeek). 

Massive thanks to the original developer for their work. This project is open-sourced for educational purposes and community benefit.

## Compatibility
- Supports rootless jailbreaks.
- Tested and verified on iOS 15 - iOS 18 (and likely future versions, as it hooks fundamental SpringBoard events).

## Build Instructions
This project requires [Theos](https://theos.dev/).
```bash
make package
```
