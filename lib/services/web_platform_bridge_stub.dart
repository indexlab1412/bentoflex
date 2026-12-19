/// Non-web stub for PWA install & Web Share interop.
bool webCanInstallPwa() => false;

Future<bool> webPromptInstallPwa() async => false;

Future<bool> webShareText({
  required String title,
  required String text,
  required String url,
}) async =>
    false;

void webOpenExternalUrl(String url) {}
