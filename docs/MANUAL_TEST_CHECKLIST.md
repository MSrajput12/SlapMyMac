# Manual test checklist

Nothing below has been verified yet. Tick on your own Mac.

Mac model: ______   macOS: ______   Xcode: ______   Date: ______

## Build and basics
- [ ] `./build.sh` passes all tests and produces `dist/Slap My Mac.app`
- [ ] App launches; menu bar icon appears; first-launch window opens
- [ ] Logo and app icon look correct in Finder, window and menu bar
- [ ] Light, dark and system appearance all readable
- [ ] Window can be resized to its minimum without clipped controls

## Coming from SlapVoice
- [ ] Library, selected voice and detection settings appear in Slap My Mac
- [ ] The name reads "Slap My Mac" in the menu bar menu, window, About and Finder

## Library and playback
- [ ] Import several files; import a folder with subfolders; drag and drop files and a folder
- [ ] MP3, WAV, M4A, AAC, AIFF, CAF each import and play
- [ ] A damaged or unsupported file is reported, not crashed on
- [ ] Preview, stop, pause, resume, waveform progress, volume
- [ ] Select a voice; switching asks for confirmation; only one is active
- [ ] Rename and delete; originals untouched
- [ ] Quit and reopen: library, selection and settings remain

## Motion sensor (new in 1.1.0)
- [ ] Detection → Motion sensor → enable: status becomes active, no microphone indicator
- [ ] Level bar moves when the Mac is tapped
- [ ] Calibration completes and Apply changes the sensitivity
- [ ] 20 gentle palm-rest taps: ___ / 20 played
- [ ] 2 minutes of typing: ___ false triggers
- [ ] 2 minutes of trackpad clicking: ___ false triggers
- [ ] 2 minutes of loud music from the speakers: ___ false triggers
- [ ] Lift, carry, tilt and open or close the lid: ___ false triggers
- [ ] 10 desk knocks: ___ triggers
- [ ] The played voice never retriggers itself
- [ ] Switch to Microphone and back: only the selected method runs

## Microphone method
- [ ] Permission prompt appears only after enabling detection with the microphone
- [ ] Listening test level bar reacts to the microphone
- [ ] Calibration completes and Apply changes the sliders
- [ ] 20 gentle palm-rest taps: ___ / 20 played
- [ ] 2 minutes of typing, speech and music: ___ false triggers
- [ ] Plays only once per tap; cooldown respected

## Background and lifecycle
- [ ] Window closed: taps still play
- [ ] Pause/resume and start/stop from the menu bar
- [ ] Sleep 1 min, wake: detection resumes by itself, same voice and settings
- [ ] Repeat sleep/wake 5 times: still one playback per tap
- [ ] Lock screen / display sleep, then return
- [ ] Switch user and back
- [ ] Plug in and unplug headphones or change input device
- [ ] Revoke microphone access: status changes; restore it: recovers
- [ ] Launch at Login: enable, log out and in, then restart the Mac
- [ ] "Start Monitoring Automatically" off: next launch starts switched off
- [ ] Opening a second copy does not create a second menu bar icon
- [ ] After monitoring is stopped, the microphone indicator disappears
- [ ] Activity Monitor: CPU and memory stay steady over 30 minutes
- [ ] Exported diagnostic log contains no file names or personal paths
