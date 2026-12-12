# Q1 Keychron Controller

A free macOS menu bar controller for the **Keychron Q1 Pro**: lighting, profiles, battery status and compatible keyboard modes. Version **1.3.3**, for **macOS 26+ on Apple Silicon**. The app interface supports English, Portuguese and Spanish, with English as the default. Change it in Automations → Language.

[Website](https://brunobacelar.github.io/q1-keychron-controller/) · [Latest release](https://github.com/BrunoBacelar/q1-keychron-controller/releases/latest) · [Product facts](https://brunobacelar.github.io/q1-keychron-controller/product.md)

## Features

- Lighting power, 22 effects, brightness, hue, saturation and speed.
- Saved lighting profiles and day/night scheduling.
- Battery readings and optional low-battery notifications when supported by the device.
- USB control and Bluetooth transport on compatible firmware.
- Mac/Windows mode control when supported by the installed firmware.
- Starts at login optionally; controls remain local.

## Compatibility

This application targets the **Q1 Pro**, not every keyboard named Q1. Bluetooth lighting control and software mode switching use compatible firmware/protocol extensions; do not assume they work with stock firmware. Firmware flashing is not included in this release. No changes are made to keyboard firmware by installing the app.

The app is locally signed and is not notarized by Apple. macOS may require confirmation to open it. Input Monitoring permission can be required for the selected Bluetooth HID connection. Operational diagnostics do not record typed text.

## Build and verification

```sh
zsh build-app.sh
```

This produces `dist/Q1 Keychron Controller.app`. Xcode and Swift are required. The bundle identifier and internal executable identifier remain stable so an upgrade can retain preferences. The new public name is **Q1 Keychron Controller**.

Version 1.3.3 adds English, Portuguese and Spanish with immediate language switching. The build passed signature verification, isolated profile-model tests and localization tests. A full test across other keyboards and firmware versions has not been completed.

Source code, website and releases are public. No open-source licence has been granted by publishing the source; copyright remains with its author unless a licence is added explicitly. No private preferences, hardware logs or firmware images are included in this repository.

Independent software by Bruno Bacelar; not affiliated with or endorsed by Keychron.

Support: [bruno_bacelar@outlook.com](mailto:bruno_bacelar@outlook.com).
