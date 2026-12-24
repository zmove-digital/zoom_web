import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<void> downloadPlatformBytes(
  List<int> bytes,
  String filename,
  String mimeType,
) async {
  final Uint8List data = Uint8List.fromList(bytes);
  final JSArray<web.BlobPart> parts = <web.BlobPart>[data.buffer.toJS].toJS;
  final web.Blob blob = web.Blob(parts, web.BlobPropertyBag(type: mimeType));
  final String url = web.URL.createObjectURL(blob);
  final web.HTMLAnchorElement link =
      web.document.createElement('a') as web.HTMLAnchorElement;
  link.href = url;
  link.download = filename;
  link.style.display = 'none';
  web.document.body!.appendChild(link);
  link.click();
  link.remove();
  // Revoga após o navegador iniciar o download.
  Future<void>.delayed(const Duration(seconds: 10), () {
    web.URL.revokeObjectURL(url);
  });
}
