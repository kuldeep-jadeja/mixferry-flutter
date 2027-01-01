import '../core/playlist_link.dart';
import 'models.dart';

/// A problem whose message is written for the person who uses the app.
class UserError implements Exception {
  const UserError(this.message);
  final String message;
  @override
  String toString() => message;
}

String errorText(Object error) {
  if (error is UserError) return error.message;
  // A mistake in the app itself. Its text is for programmers.
  if (error is Error) return 'Something went wrong';
  try {
    // Supabase's errors carry their text here.
    return (error as dynamic).message as String;
  } catch (_) {
    return 'Something went wrong';
  }
}

/// Where the library lives and where songs are found.
abstract class Backend {
  /// True when this phone does the reading and searching itself, without a server.
  bool get onDevice;

  /// Null when there is nothing to sign in to.
  Accounts? get accounts;

  Future<List<Playlist>> fetchLibrary();
  Future<List<Track>> fetchTracks(String playlistId);

  /// Where playlists can be brought over from.
  List<Source> get sources;

  /// Add a playlist, or refresh it when it is already in the library. Returns its id.
  Future<String> requestImport(PlaylistLink link);

  /// Ask for a search and wait for the answer. Saved searches come back at once.
  /// [videos] adds ordinary videos to the songs, for a song that YouTube Music does not have.
  Future<SearchAnswer> search(String query, {bool videos = false, required bool Function() cancelled});

  /// True when the user may choose which video belongs to this song.
  bool canChooseVideo(Track track);

  /// Gives a song a video from a search, in every playlist. Returns the song as it is now.
  Future<Track> chooseVideo(String trackId, String searchId, String youtubeId);

  Future<String> createPlaylist(String title);
  Future<void> renamePlaylist(String id, String title);
  Future<void> removePlaylist(String id);

  /// Returns false when the song was already in the playlist.
  Future<bool> addTrack(String playlistId, String trackId);

  /// Returns false when the song was already in the playlist.
  Future<bool> addSearchResult(String playlistId, String searchId, String youtubeId);

  /// Only for own playlists: they hold every song once, so the track id is enough.
  Future<void> removeTrack(String playlistId, String trackId);

  /// Puts a song right before another one in an own playlist. Null means at the end.
  Future<void> moveTrack(String playlistId, String trackId, String? beforeId);

  /// The whole library as text, to keep somewhere else. Null when a server keeps it already.
  Future<String> Function()? get backUp;

  /// Adds what is in a backup and not in the library. Nothing is removed or changed.
  /// Returns the number of new playlists.
  Future<int> Function(String text)? get restore;
}

class Account {
  const Account({required this.id, required this.isGuest, this.email});
  final String id;
  final bool isGuest;
  final String? email;
}

abstract class Accounts {
  Account? get current;
  Stream<Account?> get changes;

  /// What went wrong at Google. Null means that the account already has a library.
  Stream<String?> get problems;

  /// A guest keeps the library: Google is linked to the same account.
  Future<void> continueWithGoogle({required bool isGuest});
  Future<void> signOut();
}
