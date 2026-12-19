import 'dart:js_interop';

@JS('bentoCanInstallPWA')
external bool _bentoCanInstallPWA();

@JS('bentoPromptInstallPWA')
external JSPromise<JSBoolean> _bentoPromptInstallPWA();

@JS('bentoShareText')
external JSPromise<JSBoolean> _bentoShareText(JSString title, JSString text, JSString url);

@JS('bentoOpenExternalUrl')
external void _bentoOpenExternalUrl(JSString url);

bool webCanInstallPwa() {
  try {
    return _bentoCanInstallPWA();
  } catch (_) {
    return false;
  }
}

Future<bool> webPromptInstallPwa() async {
  try {
    final result = await _bentoPromptInstallPWA().toDart;
    return result.toDart;
  } catch (_) {
    return false;
  }
}

Future<bool> webShareText({
  required String title,
  required String text,
  required String url,
}) async {
  try {
    final result = await _bentoShareText(title.toJS, text.toJS, url.toJS).toDart;
    return result.toDart;
  } catch (_) {
    return false;
  }
}

void webOpenExternalUrl(String url) {
  try {
    _bentoOpenExternalUrl(url.toJS);
  } catch (_) {}
}
