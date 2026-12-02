# Permissions

| Permission | Why | When asked |
|---|---|---|
| Microphone (microphone method only) | Hear the thud of a tap | Only after you enable detection with the microphone selected |
| Login item | Start at login | Only if you turn on Launch at Login |

The **motion sensor** method requests no permission. The test script read the sensor without root or a
prompt from Terminal; how macOS treats the app itself has not been verified. If macOS blocks it, Diagnostics
shows the error, and **System Settings → Privacy & Security → Input Monitoring** is the place to check.

Slap My Mac asks for nothing else: no Accessibility, Input Monitoring, notifications, network or file-wide
access. "Ignore hits while typing or clicking" reads only *how long ago* the last key press or click was.

## Microphone (only if you choose it)

If you chose Don't Allow: **System Settings → Privacy & Security → Microphone → Slap My Mac → on.**
Slap My Mac checks every few seconds; macOS may ask you to quit and reopen it.

While monitoring is active macOS shows an orange microphone indicator. This is expected.

Use the built-in microphone: **System Settings → Sound → Input → MacBook Air Microphone.**

## Launch at Login

Turn it on in Slap My Mac → Settings. If the status says approval is needed:
**System Settings → General → Login Items** and allow Slap My Mac. macOS controls this setting; if you
switch it off there, Slap My Mac respects that.
