// Copyright 2026 ZOOM. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// Web-only implementation using dart:js_util.
// This file is only imported on web via conditional import.

// ignore: avoid_web_libraries_in_flutter
// ignore: uri_does_not_exist
import 'dart:js_util' as js_util;

/// Captura a URL bruta (com hash) que foi salva no `index.html` ANTES do
/// Flutter carregar. Isso evita que o `clearAuthUrlParameters` do
/// `supabase_flutter` remova os parâmetros de autenticação (`type`, `error`,
/// etc.) antes que a gente possa inspecioná-los.
String? getRawLaunchUrlFromJs() {
  try {
    // `window` global is available via `js_util.globalThis`
    return js_util.getProperty(js_util.globalThis, '__zoom_launch_url') as String?;
  } catch (_) {
    return null;
  }
}
