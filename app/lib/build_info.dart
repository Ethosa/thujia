/// App version baked in at compile time. Override with
/// `--dart-define=THUJIA_VERSION=` / `THUJIA_VERSION_CODE=` from the
/// Windows build script so About does not spawn sidecar EXEs.
class BuildInfo {
  static const versionName = String.fromEnvironment(
    'THUJIA_VERSION',
    defaultValue: '1.10.0',
  );
  static const versionCode = String.fromEnvironment(
    'THUJIA_VERSION_CODE',
    defaultValue: '100',
  );
}
