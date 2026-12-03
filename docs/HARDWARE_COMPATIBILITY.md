# Hardware compatibility

## Detection routes (checked 1 December 2026)

| Route | Finding | Used |
|---|---|---|
| Core Motion `CMMotionManager` | Apple lists iOS, iPadOS, Mac Catalyst, visionOS and watchOS. Native macOS is not listed. [Apple docs](https://developer.apple.com/documentation/coremotion/cmmotionmanager) | No |
| IOKit HID `AppleSPUHIDDevice` | **Undocumented.** Community projects read the Apple silicon accelerometer this way and say root is needed. [macimu](https://pypi.org/project/macimu/), [olvvier/apple-silicon-accelerometer](https://github.com/olvvier/apple-silicon-accelerometer) | **Yes, default, labelled experimental** |
| Microphone through `AVAudioEngine` | Public API, needs the user's permission | **Yes, alternative** |

Slap My Mac has no root helper. It reads the sensor from the normal app process.

## Measured on the owner's MacBook Air

Standalone test script (not the app), 1 December 2026. Model identifier and macOS version were not recorded.

| Measurement | Result |
|---|---|
| Run as root | No |
| Sample rate | about 796 per second |
| Strongest movement while untouched | 0.0028 g |
| Gentle palm-rest taps detected | 6, at 0.105–0.158 g |
| Typing and trackpad clicking | Not reported |

This shows that the sensor can be read and that taps stand well clear of resting noise on that one Mac.
It does **not** verify the app's detector, or how well it ignores typing.

## Motion sensor algorithm

1. The drivers are asked to report (previous values are restored when detection stops).
2. Gravity and slow tilting are removed with a 60 ms high-pass filter.
3. A jolt above the threshold set by **sensitivity** opens a window: 0.25 g at 0%, about 0.071 g at 50%,
   0.02 g at 100%.
4. With false-trigger reduction, the Mac must have been still just before the jolt and settle within
   about 0.15 s. This is meant to reject lifting and carrying.

## Microphone algorithm

1. Audio is cut into 5 ms frames; a sudden jump above the room's noise floor opens a 150 ms window.
2. The peak must reach the **trigger threshold**.
3. The rise above the noise floor must meet the margin set by **sensitivity** (36 dB at 0%, 10 dB at 100%).
4. With false-trigger reduction: the sound must die away quickly, and enough of its energy must be below
   about 1 kHz (Strict and Balanced).

## Both methods

Hits within 0.5 s of a key press or click are ignored (optional). Detection is muted during playback and for
0.6 s afterwards, so speaker vibration or sound cannot retrigger. The cooldown limits how often audio plays.

All constants were set using synthetic signals (the sensor defaults also against the tap strengths above).

## Models

| Mac | Motion sensor | Microphone |
|---|---|---|
| Owner's MacBook Air | Read by the test script; app mode not yet run | Version 1.0.0 was built and run |
| Other Apple silicon MacBooks | Not tested; some may have no readable sensor | Not tested |
| Desktop Macs, Intel Macs | Expected to be unavailable, not tested | Universal build configured, not tested |

## Expected limitations

Both methods:

- Neither can tell a tap from every similar event (desk knock, object put down).
- No detection while asleep or with the lid closed (unless the Mac stays awake with an external display).
- With "Pause detection while the display sleeps" on (default), there is no detection while the display is
  off. With it off, detection may use more battery.

Motion sensor:

- The interface may change or disappear with any macOS update.
- Use on a lap, sofa or in a moving vehicle is untested and likely less reliable.

Microphone:

- Drum beats and other sharp sounds from speakers can trigger it; loud rooms reduce reliability.
- Taps on a soft surface, or very light taps, may be missed.
- macOS microphone processing may soften transients; calibrate on your own Mac.
- An active microphone may prevent the Mac from idle sleeping.
- A Bluetooth headset as default input will usually not hear taps, and its sound quality may drop.
