import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Turns a technical error into one plain sentence that says what to do.
/// Used where a failure used to be shown as "Could not reach the server" every time.
String describeError(Object e) {
  if (e is PostgrestException) {
    final code = e.code ?? '';
    final text = e.message;
    if (code == 'PGRST202' || code == '42883') {
      return 'The database is missing a function the app needs ($text). Run the latest migrations in Supabase, then try again.';
    }
    if (code == '42703' || code == 'PGRST204' || code == '42P01') {
      return 'The database is missing a table or column the app needs ($text). Run the latest migrations in Supabase, then try again.';
    }
    if (code == '42501') {
      return 'The database refused this action for your role.';
    }
    if (code == 'PGRST301' || text.toLowerCase().contains('jwt')) {
      return 'Your sign-in expired. Sign out and sign in again.';
    }
    return 'Server error${code.isEmpty ? '' : ' ($code)'}: $text';
  }
  if (e is AuthException) {
    return 'Your sign-in expired. Sign out and sign in again.';
  }
  final raw = e.toString();
  if (e is TimeoutException ||
      e is http.ClientException ||
      raw.contains('SocketException') ||
      raw.contains('Failed host lookup')) {
    return 'Could not reach the server. Check your connection and try again.';
  }
  return 'Something unexpected happened: $raw';
}