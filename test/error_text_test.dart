import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:medivo/core/network/error_text.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('a missing database function points to the migrations', () {
    final t = describeError(const PostgrestException(
      message: 'Could not find the function public.start_forecast_run',
      code: 'PGRST202',
    ));
    expect(t, contains('missing a function'));
    expect(t, contains('migrations'));
    expect(t, contains('start_forecast_run'));
  });

  test('a missing column is explained', () {
    final t = describeError(const PostgrestException(
      message: 'column "metrics" does not exist',
      code: '42703',
    ));
    expect(t, contains('missing a table or column'));
  });

  test('an expired sign-in tells the person to sign in again', () {
    final t = describeError(const PostgrestException(message: 'JWT expired', code: 'PGRST301'));
    expect(t.toLowerCase(), contains('sign in again'));
  });

  test('a permission refusal is explained', () {
    final t = describeError(const PostgrestException(message: 'permission denied', code: '42501'));
    expect(t, contains('refused'));
  });

  test('an unknown server error keeps its code and text', () {
    final t = describeError(const PostgrestException(message: 'duplicate key', code: '23505'));
    expect(t, contains('23505'));
    expect(t, contains('duplicate key'));
  });

  test('a timeout is a connection problem', () {
    expect(describeError(TimeoutException('slow')), contains('Could not reach the server'));
  });

  test('anything else is reported without hiding it', () {
    expect(describeError(StateError('boom')), contains('boom'));
  });
}