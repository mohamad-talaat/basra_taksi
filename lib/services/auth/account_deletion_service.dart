import 'package:basra_taksi/services/auth/auth_storage_helper.dart';
import 'package:basra_taksi/services/backend_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

enum AccountDeletionResult { success, notSignedIn, reauthFailed, backendFailed, firebaseFailed }

/// Store-compliant account deletion (Google Play / App Store data-deletion policies).
///
/// Order matters:
///  1. fresh sign-in (the server refuses deletion on a stale session);
///  2. backend hard-delete/anonymisation — if it fails NOTHING else is touched, so the user can retry;
///  3. Firebase Auth record removal;
///  4. wipe of every local store.
class AccountDeletionService {
  AccountDeletionService({
    required GoogleSignIn googleSignIn,
    BackendService? backend,
    FirebaseAuth? auth,
  })  : _googleSignIn = googleSignIn,
        _backend = backend ?? BackendService(),
        _auth = auth ?? FirebaseAuth.instance;

  static const _freshLoginWindow = Duration(minutes: 4);

  final GoogleSignIn _googleSignIn;
  final BackendService _backend;
  final FirebaseAuth _auth;

  Future<AccountDeletionResult> deleteAccount() async {
    final user = _auth.currentUser;
    if (user == null) return AccountDeletionResult.notSignedIn;

    if (!await _hasFreshLogin(user) && !await _reauthenticate(user)) {
      return AccountDeletionResult.reauthFailed;
    }

    final backendResult = await _deleteOnBackend(user);
    if (backendResult != AccountDeletionResult.success) return backendResult;

    if (!await _deleteFirebaseUser(user)) return AccountDeletionResult.firebaseFailed;

    await AuthStorageHelper.wipeAllLocalData();
    return AccountDeletionResult.success;
  }

  Future<bool> _hasFreshLogin(User user) async {
    try {
      final authTime = (await user.getIdTokenResult()).authTime;
      return authTime != null && DateTime.now().difference(authTime) < _freshLoginWindow;
    } catch (_) {
      return false;
    }
  }

  Future<AccountDeletionResult> _deleteOnBackend(User user) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final idToken = await user.getIdToken(true);
      if (idToken == null) return AccountDeletionResult.backendFailed;

      final response = await _backend.deleteAccount(user.uid, idToken);
      if (response.status >= 200 && response.status < 300) return AccountDeletionResult.success;

      final canRetry = response.reauthRequired && attempt == 0;
      if (!canRetry) break;
      if (!await _reauthenticate(user)) return AccountDeletionResult.reauthFailed;
    }
    return AccountDeletionResult.backendFailed;
  }

  Future<bool> _deleteFirebaseUser(User user) async {
    try {
      await user.delete();
      return true;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-not-found') return true;
      if (e.code != 'requires-recent-login' || !await _reauthenticate(user)) return false;
      try {
        await user.delete();
        return true;
      } catch (_) {
        return false;
      }
    } catch (_) {
      return false;
    }
  }

  Future<bool> _reauthenticate(User user) async {
    try {
      final providers = user.providerData.map((info) => info.providerId).toSet();

      if (providers.contains('google.com')) {
        await _googleSignIn.signOut(); // force the account chooser: a real re-login
        final account = await _googleSignIn.signIn();
        if (account == null) return false;

        final tokens = await account.authentication;
        await user.reauthenticateWithCredential(GoogleAuthProvider.credential(
          accessToken: tokens.accessToken,
          idToken: tokens.idToken,
        ));
        return true;
      }

      if (providers.contains('apple.com')) {
        await user.reauthenticateWithProvider(AppleAuthProvider());
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }
}
