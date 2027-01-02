import 'package:web/web.dart' as web;

/// Handle para uma aba aberta no navegador.
class ExternalBrowserTab {
  ExternalBrowserTab._(this._window);

  final web.Window _window;

  void redirect(String url) {
    _window.location.replace(url);
  }

  void close() {
    _window.close();
  }
}

/// Abre uma aba imediatamente. Deve ser chamado de forma síncrona dentro do
/// handler de clique do usuário para não ser barrado pelo bloqueador de pop-ups.
ExternalBrowserTab? openExternalTabNow(String url) {
  final web.Window? opened = web.window.open(url, '_blank');
  if (opened == null) return null;
  return ExternalBrowserTab._(opened);
}

void openExternalUrl(String url) {
  web.window.open(url, '_blank');
}
