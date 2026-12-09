// Opens a sign-in page in the browser and waits for the page to send the
// browser back to dbscope. Conditional export: a loopback HTTP server on
// macOS (RFC 8252 §7.3), a popup on web.
export 'browser_sign_in_io.dart' if (dart.library.js_interop) 'browser_sign_in_web.dart';
