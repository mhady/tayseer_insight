import 'dart:async';
import 'dart:io';

/// Whether the phone can reach the internet right now.
///
/// Used by the home screen: voice search (the phone's speech recogniser needs
/// the network) is the default screen when online, the plain list of suras when
/// not. A DNS lookup is enough and needs no extra plugin or permission beyond
/// INTERNET, which the app already uses.
class Connectivity {
  Connectivity._();

  /// Replaced in tests.
  static Future<bool> Function() checker = _lookup;

  /// Never throws: any failure counts as offline.
  static Future<bool> isOnline() async {
    try {
      return await checker();
    } catch (_) {
      return false;
    }
  }

  static const _hosts = ['google.com', 'quraat.info'];

  static Future<bool> _lookup() async {
    for (final host in _hosts) {
      try {
        final found = await InternetAddress.lookup(host)
            .timeout(const Duration(seconds: 3));
        if (found.isNotEmpty && found.first.rawAddress.isNotEmpty) return true;
      } on SocketException {
        // try the next host
      } on TimeoutException {
        // try the next host
      }
    }
    return false;
  }
}
