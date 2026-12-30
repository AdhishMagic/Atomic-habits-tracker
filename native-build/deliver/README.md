# Existing official release assets
Source ZIP intentionally omits installer binaries and private signing keys. These public-facing download paths require the owner's private Site sign-in where applicable:

- Android v1.5: https://atomic-habit-personal-tracker.humblecrown128.chatgpt.site/downloads/android
- Windows v1.1 Setup: https://atomic-habit-personal-tracker.humblecrown128.chatgpt.site/downloads/windows
- Windows portable zip: https://atomic-habit-personal-tracker.humblecrown128.chatgpt.site/downloads/windows-zip

If testing the advertised release digests with node scripts/test-downloads.mjs from atomic-habit, save those exact files in this folder as:

| Name | SHA-256 |
|---|---|
| AtomicHabit-Android-v1.5.apk | 09b47d5a6b83d04fc57bc62b434f5e986baafad6c6ecf52ee686f5f9149ffbee |
| AtomicHabit-Windows-v1.1-Setup-x64.exe | 458770af45c38e50ee12dac86a142bfb9b2a7eab3ef86b11f54c9e0d9d835591 |
| AtomicHabit-Windows-v1.1.zip | 608411a13e19574d57026910a7388861b829965d4bac38bb01930fe990a074f4 |

Custom builds have different digests. Update nativeReleases in worker/index.js before publishing your own binaries. The production seed route accepts only the declared bytes.
