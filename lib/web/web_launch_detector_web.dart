// Copyright 2026 ZOOM. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// ignore_for_file: avoid_web_libraries_in_flutter

import 'package:web/web.dart' as web;

/// Chave exata do `code-verifier` PKCE gravada pelo `gotrue` via
/// `SharedPreferencesGotrueAsyncStorage` (prefixo `flutter.` + chave interna
/// `supabase.auth.token-code-verifier`).
const String kPkceVerifierKey =
    'flutter.supabase.auth.token-code-verifier';

/// Lê o `code-verifier` do `localStorage` no navegador antes de
/// `Supabase.initialize` consumi-lo.
String? readPkceVerifier() {
  try {
    final storage = web.window.localStorage;
    return storage.getItem(kPkceVerifierKey);
  } catch (_) {
    return null;
  }
}
