# Troubleshooting

Start with the **Diagnostics** screen, which shows status and the last error.

| Problem | What to do |
|---|---|
| No window or Dock icon after launch | Normal. Use the menu bar icon, or open the app again from Finder. |
| Menu bar icon not visible | The menu bar may be full, especially beside the notch. Quit other menu bar apps. |
| "Tap Detection Not Enabled" | Dashboard → choose a method → Enable Tap Detection. |
| Sensor: "Detection could not be started" | Quit any old copy, then Retry. Diagnostics shows `SlapMyMac.MotionSensor code …`: `1` means no sensor was found; `-536870174` means macOS refused access (check Privacy & Security → Input Monitoring). Otherwise use the microphone. |
| Sensor: no movement on the level bar | Same as above. A macOS update may have changed the undocumented interface. |
| Sensor: taps are missed | Run Calibration, or raise sensitivity. |
| Sensor: typing or small bumps trigger | Lower sensitivity, keep "Ignore hits while typing or clicking" and "Reduce false triggers" on. |
| "Microphone Access Denied" | See [PERMISSIONS.md](PERMISSIONS.md). To be asked again: `tccutil reset Microphone com.slapmymac.SlapMyMac` |
| Microphone: taps are missed | Run Calibration. Then raise sensitivity, move threshold further from 0, or use Responsive. Check the input device. |
| Microphone: plays on unrelated noises | Use Strict, lower sensitivity, move threshold nearer 0, increase cooldown. |
| Nothing triggers right after typing | Intended: 0.5 s guard. It can be switched off. |
| Test Trigger works, real taps do not | Playback is fine. Check the Listening test level bar on the Detection screen. |
| Test Trigger says cooling down | Wait for the cooldown to end. |
| No sound | Select a voice, check app volume, Mac volume and output device, press Sound Test. |
| "Could Not Play Audio" | Delete the item and import it again. |
| Import skipped files | Formats: MP3, M4A, M4B, MP4, AAC, AC3, WAV, AIFF, AIFC, CAF, FLAC, AU, SND. Protected or damaged files cannot be used. |
| Not working after wake | Wait a few seconds; failed starts are retried after 1, 2, 4, 8 and 15 s. Then Diagnostics → Retry Detection and export the log. |
| Launch at Login fails | Move the app to /Applications; check General → Login Items. |
| Reset all settings | Quit, then `defaults delete com.slapmymac.SlapMyMac` (library is kept). |
| Build fails | See [BUILD_INSTRUCTIONS.md](../BUILD_INSTRUCTIONS.md). |
