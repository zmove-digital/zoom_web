// Copyright 2026 ZOOM. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// Conditional export for web vs non-web.
// The analyzer will only see this file and the stub; the web implementation
// is imported via conditional import in the library that uses it.

/// Stub implementation for non-web platforms.
String? getRawLaunchUrlFromJs() => null;
