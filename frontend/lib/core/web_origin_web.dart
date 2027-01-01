import 'package:web/web.dart' as web;

/// Current browser origin (scheme + host + port), independent of the page path.
String currentOrigin() => web.window.location.origin;
