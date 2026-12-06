// TEMPORARY file so the app builds before Firebase is set up.
// Run `flutterfire configure` in the project folder: it REPLACES this file
// with your real Firebase settings. Until then push notifications stay off
// (PushService catches the error) and everything else works.
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform => throw UnsupportedError(
    'Firebase is not configured yet. Run: flutterfire configure',
  );
}
