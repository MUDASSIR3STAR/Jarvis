# Jarvis for Android (Flutter)

A voice assistant app. Speak or type in English, Tamil, Hindi or Urdu. It opens apps (WhatsApp, YouTube, Instagram, Facebook, Gmail, Maps, Telegram, Spotify), opens the dialer, searches Google, plays on YouTube, sets timers, tells the time, and answers anything else with Claude.

## Build it (about 30 minutes the first time)

1. Install Flutter from https://docs.flutter.dev/get-started/install and Android Studio (for the Android SDK). Run `flutter doctor` and fix anything it flags.
2. Create a fresh project:
       flutter create jarvis
       cd jarvis
3. Add the packages:
       flutter pub add speech_to_text flutter_tts url_launcher http shared_preferences
4. Copy this folder's files over the new project:
   - `lib/main.dart` replaces `lib/main.dart`
   - `android/app/src/main/AndroidManifest.xml` replaces the file at the same path
5. Connect your phone (USB debugging on) and run:
       flutter run
6. To get an installable file you can keep:
       flutter build apk --release
   The APK is at `build/app/outputs/flutter-apk/app-release.apk`. Copy it to your phone and open it.

## First use

- Tap the mic and allow microphone access.
- Pick your language from the menu at the top.
- Tap the key icon and paste your Claude API key (from console.anthropic.com) so Jarvis can answer open questions. Without a key, the built-in commands still work.

## Notes

- Tamil, Hindi and Urdu voice recognition and speech depend on your phone. If speech output is silent, install the language's voice in Settings > Accessibility > Text-to-speech output. If Tamil recognition fails, install the Tamil language pack in Google's speech services.
- The API key is stored on your phone, so do not give the APK to other people with a key saved. For a public release, move the Claude call to a small server of your own.
- It listens when you tap the mic. An always-on "Hey Jarvis" wake word needs a separate wake-word service and is not included.
- Opening apps uses their links, so the app must be installed, otherwise it opens the website instead.
- iPhone: the same code can run on iOS with a Mac and an Apple developer account, but iOS needs extra permission text in Info.plist and blocks some app opening.
- This code has not been compiled or run yet. If `flutter run` shows an error, paste it here and I will fix it.
