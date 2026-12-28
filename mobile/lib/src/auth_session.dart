import 'dart:async';

import 'package:flutter/foundation.dart';

import 'auth_api.dart';

/// Holds auth tokens in memory only and coordinates single-flight refreshes.
class AuthSession extends ChangeNotifier {
  AuthSession(this._authApi, {this.onSignedOut});

  final AuthApi _authApi;
  final VoidCallback? onSignedOut;

  AuthTokens? _tokens;
  Future<bool>? _refreshing;
  bool _expiredWhileBusy = false;

  String? get accessToken => _tokens?.accessToken;
  DateTime? get expiresAt => _tokens?.expiresAt;
  bool get isSignedIn => _tokens != null;

  /// True when a refresh returned 401 while a call was active.
  bool get expiredWhileBusy => _expiredWhileBusy;

  void signIn(AuthTokens tokens) {
    _tokens = tokens;
    _expiredWhileBusy = false;
    notifyListeners();
  }

  /// Refreshes the session at most once concurrently.
  /// Returns true if new tokens were stored, false if refresh failed or was unauthorized.
  /// Network failures keep the current session intact so the user appears offline instead of signed out.
  Future<bool> refreshSession({bool inCall = false}) {
    final inflight = _refreshing;
    if (inflight != null) return inflight;
    final token = _tokens?.refreshToken;
    if (token == null) return Future.value(false);

    final future = _doRefresh(token, inCall: inCall);
    _refreshing = future;
    future.whenComplete(() {
      if (_refreshing == future) _refreshing = null;
    });
    return future;
  }

  Future<bool> _doRefresh(String refreshToken, {required bool inCall}) async {
    try {
      final next = await _authApi.refresh(refreshToken);
      // Only apply if the user has not signed out while refreshing.
      if (_tokens == null) return false;
      _tokens = next;
      _expiredWhileBusy = false;
      notifyListeners();
      return true;
    } on AuthUnauthorized {
      if (inCall) {
        _expiredWhileBusy = true;
        notifyListeners();
      } else {
        _clearLocal();
      }
      return false;
    } on AuthInvalid {
      if (inCall) {
        _expiredWhileBusy = true;
        notifyListeners();
      } else {
        _clearLocal();
      }
      return false;
    } catch (_) {
      // Unreachable backend: keep tokens so the app shows offline instead of signing out.
      return false;
    }
  }

  /// Completes a deferred sign-out after an active call finishes.
  void finishDeferredSignOut() {
    if (_expiredWhileBusy) {
      _clearLocal();
    }
  }

  /// Logs out best-effort on the server and always clears tokens locally.
  Future<void> logout() async {
    final token = _tokens?.accessToken;
    _clearLocal();
    if (token != null) {
      try {
        await _authApi.logout(token);
      } catch (_) {
        // Always sign out locally even if the backend cannot be reached.
      }
    }
  }

  void _clearLocal() {
    _tokens = null;
    _expiredWhileBusy = false;
    onSignedOut?.call();
    notifyListeners();
  }
}
