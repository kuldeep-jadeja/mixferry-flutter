# Mixferry (Flutter app)

Paste the link of a public Spotify or YouTube playlist. Mixferry finds the songs of Spotify on YouTube and plays the list in a YouTube player. You can also search for a single song, play it, and save it in a playlist of your own, in the order you like.

This is the Android and iOS app. The website, its worker and the database live in a separate repository.

## Features

- Bring over a public Spotify playlist from its link, and update it later. On Android you can also share the playlist from Spotify to Mixferry.
- Bring over a public or unlisted YouTube or YouTube Music playlist in the same way (on-phone mode only). Its videos can play at once, because there is nothing to search for.
- Search for songs and save them in your own playlists. Rename, reorder and remove as you like.
- Choose the video yourself when a song has none or the wrong one (on-phone mode only).
- Play queue with shuffle, repeat all and repeat one. "Up next" shows what follows: tap, drag or take out songs, or add one with "Play next" and "Add to queue".
- The small player shows the picture of the song. The large player switches between the image and the video, and remembers the choice.
- The app opens with the same queue, song and place in the song as before, paused.
- Drag the ferry to move through a song. A sleep timer stops the music after a while, or after the current song.
- Sort the library, find a song inside a playlist, and repeat a recent search.
- Save a copy of the library to a file and bring it back, for example on a new phone (on-phone mode only).
- Light and dark, or the same as the phone.
- Media controls outside the app: a notification on Android, Now Playing on iOS.
- Layouts for phones, phones on their side, and tablets.

## Design

The library is a sea and every playlist is a wave with a colour of its own. That colour follows the playlist onto its page and into the player. A small ferry shows how far a song, or an import, has come. The water moves only while music plays, and never when the phone asks for less motion.

- Colours: `Palette` (light and dark) and `Tide` (the playlists) in `lib/ui/theme.dart`. A test checks that text is readable on all of them.
- Waves and ferry: `lib/ui/sea.dart`.
- Typefaces: Shrikhand for titles, Instrument Sans for the rest. Both are part of the app, under the SIL Open Font License.

## Two ways to run

| | On this phone (default) | Shared with the website |
| --- | --- | --- |
| Needs a server | No | Supabase and the Mixferry worker |
| Library is kept in | A JSON file on the phone | The website's database |
| Spotify and YouTube are read by | The app | The worker |
| Login | None | Guest account, optional Google login |

The app uses Supabase only when both `SUPABASE_URL` and `SUPABASE_KEY` are set at build time.

## Set up

You need a Flutter SDK that includes Dart 3.11.5 or later. For iOS you also need a Mac with Xcode and CocoaPods; the app supports iOS 15 and later.

```sh
flutter pub get
flutter run
```

### Share the library with the website

1. Copy `env.example.json` to `env.json`. Git ignores this file.
2. Fill in the Supabase project URL and the **publishable** key. Never use the secret key here: anything built into the app can be read by the people who install it.
3. Turn on **anonymous sign-ins** in Supabase.
4. For Google login, turn on the Google provider and **manual linking**, and add `com.mixferry.mixferry://login-callback` to the redirect URLs.
5. Run the app with the file:

```sh
flutter run --dart-define-from-file=env.json
```

Imports and searches are answered only while the website's worker is running.

## Project layout

```
lib/
  core/    Matching rules, song keys, playlist links and the play queue. No network.
  data/    The two backends, the Spotify reader, and the YouTube search and playlist reader.
  state/   Library, player, search and settings (provider).
  ui/      Screens, player, theme and widgets.
android/   Background web view and the media playback service.
ios/       Audio session, Now Playing and remote commands.
test/      Unit, backend and widget tests.
```

`lib/data/backend.dart` is the interface that both backends implement.

## Checks

```sh
flutter analyze
flutter test
```

## Build a release

```sh
flutter build apk --release
flutter build ipa --release
```

Add `--dart-define-from-file=env.json` to share the library with the website.

Android release builds are still signed with the debug key. Add your own signing config in `android/app/build.gradle.kts` before you publish the app.

## Limits to know about

- **Spotify reading is unofficial.** The first 100 songs come from the public embed page. Longer playlists need an API that often refuses; then only the first 100 are imported. The app stops at about 2,000 songs.
- **YouTube search is unofficial.** Google blocks an address that searches too fast. The app rests about three seconds between songs, and pauses for 5 minutes to 1 hour after a refusal, so a long playlist takes a while to match.
- **Reading a YouTube playlist is unofficial too.** Private lists, "Watch later", liked videos and the mixes that YouTube makes up cannot be read. Live streams and removed videos are left out. A video whose owner does not allow it in other apps is skipped while playing.
- **Some songs get no video.** When no result is close enough in title, artist and length, the song is marked as not found instead of playing the wrong one. You can then choose a video yourself.
- **Sharing from Spotify or YouTube works on Android only.** iOS needs a share extension, which has to be made in Xcode.
- **Hidden and background playback break YouTube's rules.** The small player, and the large one while it shows the image, cover YouTube's video. The app also keeps the video running in the background. YouTube's terms for embedded players allow neither. Review this before you publish to an app store.
