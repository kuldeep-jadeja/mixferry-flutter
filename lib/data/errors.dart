import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'backend.dart';

/// Trying again cannot help, for example a private playlist.
class PermanentError extends UserError {
  const PermanentError(super.message);
}

/// The other side asked us to slow down. The work waits without losing an attempt.
class SlowDownError extends UserError {
  const SlowDownError(super.message, this.pause);
  final Duration pause;
}

/// The phone is offline, or the connection was lost on the way.
bool isConnectionError(Object e) =>
    e is SocketException || e is TimeoutException || e is http.ClientException || e is HandshakeException;
