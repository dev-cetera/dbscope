// The whole browser sign-in for one connection kind, and what dbscope can
// learn about the signed-in account afterwards.

import 'browser_sign_in/browser_sign_in.dart';
import 'hosted_http.dart';
import 'hosted_session.dart';
import 'manifest.dart';
import 'sign_in_request.dart';

/// What the optional account endpoints said. Each field is null when the
/// manifest has no endpoint for it.
class HostedAccount {
  const HostedAccount({required this.displayName, required this.readOnly});
  final String? displayName;
  final bool? readOnly;
}

class HostedSignIn {
  HostedSignIn(this._http);
  final HostedHttp _http;

  /// Signs in through the browser and returns the new session. On web the
  /// sign-in popup opens before the first `await`, so call this straight
  /// from a click handler.
  Future<HostedSession> signIn(HostedSignInSpec spec) async {
    final request = SignInRequest.random();
    final result = await signInInBrowser(
      (redirectUri) => request.authorizeUrl(spec, redirectUri: redirectUri),
    );
    final code = request.codeFrom(result.callback);
    return _http.exchangeCode(
      spec,
      code: code,
      redirectUri: result.redirectUri,
      codeVerifier: request.codeVerifier,
      now: DateTime.now(),
    );
  }

  /// Asks the kind's optional endpoints who is signed in and whether the
  /// login is read-only.
  Future<HostedAccount> account(HostedKindSpec kind, HostedSession session) async {
    final whoAmIUrl = kind.whoAmIUrl;
    final capabilitiesUrl = kind.capabilitiesUrl;
    return HostedAccount(
      displayName: whoAmIUrl == null ? null : await _http.whoAmI(whoAmIUrl, session),
      readOnly: capabilitiesUrl == null ? null : await _http.readOnly(capabilitiesUrl, session),
    );
  }
}
