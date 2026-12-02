import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:vpn_mastery/build_info.dart';

/// GitHub Releases client + asset downloader used by the in-app updater.
///
/// The updater intentionally talks to the public repository only: no token is
/// stored in the APK, and unauthenticated GitHub limits (60/hour) are plenty
/// for a manual update check.
class UpdateService {
  UpdateService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const repo = 'Ethosa/thujia';
  static const apiBase = 'https://api.github.com/repos/$repo';
  static const _userAgent = 'Thujia-OTA';
  static const _channel = MethodChannel('com.vpnmastery.vpn_mastery/vpn');

  void dispose() => _client.close();

  Future<UpdateCheck> check({
    String currentVersion = BuildInfo.versionName,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final response = await _client
        .get(
          Uri.parse('$apiBase/releases/latest'),
          headers: const {
            'Accept': 'application/vnd.github+json',
            'X-GitHub-Api-Version': '2022-11-28',
            'User-Agent': _userAgent,
          },
        )
        .timeout(timeout);
    if (response.statusCode == 404) {
      throw const UpdateException('No published releases yet.');
    }
    if (response.statusCode != 200) {
      throw UpdateException('GitHub returned HTTP ${response.statusCode}.');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) {
      throw const UpdateException('Unexpected GitHub release payload.');
    }
    final release = GithubRelease.fromJson(
      Map<String, dynamic>.from(decoded),
    );
    final abis = Platform.isAndroid ? await _supportedAbis() : const <String>[];
    final platform = _platformFor(abis);
    return UpdateCheck(
      release: release,
      asset: pickAsset(release, platform),
      checksums: _firstWhereOrNull(
        release.assets,
        (asset) => asset.name == 'SHA256SUMS.txt',
      ),
      currentVersion: currentVersion,
      latestVersion: release.version,
    );
  }

  /// Download [asset] into the app cache and verify SHA-256 when the release
  /// provides `SHA256SUMS.txt`. The caller keeps the file so a permission
  /// retry does not download the whole APK again.
  Future<File> download(
    UpdateCheck check, {
    void Function(int received, int total)? onProgress,
    void Function(UpdateStage stage)? onStage,
  }) async {
    final asset = check.asset;
    if (asset == null) {
      throw UpdateException(
        'No ${check.platformLabel} asset in ${check.release.tagName}.',
      );
    }
    onStage?.call(UpdateStage.downloading);
    final expected = check.checksums == null
        ? null
        : await _expectedSha(check.checksums!, asset.name);
    final directory = await updateDirectory();
    return _download(
      asset,
      directory,
      expectedSha256: expected,
      onProgress: onProgress,
      onStage: onStage,
    );
  }

  /// Download [asset] into the app cache, verify SHA-256 when the release
  /// provides `SHA256SUMS.txt`, then hand it to the platform installer.
  Future<UpdateInstallResult> downloadAndInstall(
    UpdateCheck check, {
    void Function(int received, int total)? onProgress,
    void Function(UpdateStage stage)? onStage,
  }) async {
    final file = await download(
      check,
      onProgress: onProgress,
      onStage: onStage,
    );
    onStage?.call(UpdateStage.installing);
    return install(file);
  }

  /// Platform-independent installer hand-off.
  Future<UpdateInstallResult> install(File file) async {
    if (Platform.isAndroid) {
      final result = await _channel.invokeMethod<String>('installApk', {
        'path': file.path,
      });
      return switch (result) {
        'permission' => UpdateInstallResult.permissionRequired,
        'started' => UpdateInstallResult.started,
        _ => throw const UpdateException('Android installer did not start.'),
      };
    }

    if (Platform.isWindows) {
      // Explorer uses ShellExecute, so the Inno Setup manifest can raise UAC.
      // Process.start(exe) would fail with error 740 for requireAdministrator.
      final isInstaller = file.path.toLowerCase().endsWith('.exe');
      await Process.start(
        'explorer.exe',
        [file.path],
        mode: ProcessStartMode.detached,
      );
      return isInstaller
          ? UpdateInstallResult.started
          : UpdateInstallResult.opened;
    }

    if (Platform.isLinux) {
      final appImage = Platform.environment['APPIMAGE'];
      if (appImage != null &&
          appImage.isNotEmpty &&
          file.path.toLowerCase().endsWith('.appimage')) {
        final target = File(appImage);
        final staged = File('${target.path}.update');
        await file.copy(staged.path);
        await Process.run('chmod', ['+x', staged.path]);
        await staged.rename(target.path);
        return UpdateInstallResult.restartRequired;
      }
      if (file.path.toLowerCase().endsWith('.appimage')) {
        await Process.run('chmod', ['+x', file.path]);
      }
      await Process.start(
        'xdg-open',
        [file.path],
        mode: ProcessStartMode.detached,
      );
      return UpdateInstallResult.opened;
    }

    if (Platform.isMacOS) {
      await Process.start('open', [file.path], mode: ProcessStartMode.detached);
      return UpdateInstallResult.opened;
    }

    throw const UpdateException('Automatic installation is not supported.');
  }

  Future<Directory> updateDirectory() async {
    final base = await getTemporaryDirectory();
    final directory = Directory('${base.path}${Platform.pathSeparator}updates');
    await directory.create(recursive: true);
    return directory;
  }

  Future<List<String>> _supportedAbis() async {
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('supportedAbis');
      return raw?.map((e) => '$e').toList(growable: false) ?? const [];
    } catch (_) {
      return const [];
    }
  }

  UpdatePlatform _platformFor(List<String> abis) {
    if (Platform.isAndroid) {
      if (abis.contains('arm64-v8a')) return UpdatePlatform.androidArm64;
      if (abis.contains('armeabi-v7a')) return UpdatePlatform.androidArm;
      return UpdatePlatform.androidUniversal;
    }
    if (Platform.isWindows) return UpdatePlatform.windows;
    if (Platform.isLinux) return UpdatePlatform.linux;
    if (Platform.isMacOS) return UpdatePlatform.macos;
    return UpdatePlatform.ios;
  }

  Future<String?> _expectedSha(GithubAsset checksums, String fileName) async {
    final response = await _client
        .get(
          Uri.parse(checksums.url),
          headers: const {'User-Agent': _userAgent},
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw UpdateException(
        'Could not download SHA256SUMS.txt (HTTP ${response.statusCode}).',
      );
    }
    final lines = utf8.decode(response.bodyBytes).split(RegExp(r'\r?\n'));
    for (final line in lines) {
      final parts = line.trim().split(RegExp(r'\s+'));
      if (parts.length >= 2 && parts.last == fileName) {
        return parts.first.toLowerCase();
      }
    }
    throw UpdateException('SHA256SUMS.txt has no entry for $fileName.');
  }

  Future<File> _download(
    GithubAsset asset,
    Directory directory, {
    String? expectedSha256,
    void Function(int received, int total)? onProgress,
    void Function(UpdateStage stage)? onStage,
  }) async {
    final file = File(
      '${directory.path}${Platform.pathSeparator}${asset.name}',
    );
    if (await file.exists()) await file.delete();

    final request = http.Request('GET', Uri.parse(asset.url))
      ..headers['User-Agent'] = _userAgent;
    final response = await _client
        .send(request)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200 && response.statusCode != 206) {
      throw UpdateException(
        'Download failed with HTTP ${response.statusCode}.',
      );
    }

    final total = response.contentLength ?? asset.size;
    final sink = file.openWrite();
    var received = 0;
    try {
      await for (final chunk in response.stream.timeout(
        const Duration(minutes: 5),
      )) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
    } finally {
      await sink.close();
    }

    if (expectedSha256 != null && expectedSha256.isNotEmpty) {
      onStage?.call(UpdateStage.verifying);
      final digest = await sha256.bind(file.openRead()).first;
      if (digest.toString().toLowerCase() != expectedSha256) {
        await file.delete();
        throw const UpdateException('Downloaded file failed SHA-256 check.');
      }
    }
    return file;
  }
}

class GithubRelease {
  const GithubRelease({
    required this.tagName,
    required this.name,
    required this.body,
    required this.htmlUrl,
    required this.publishedAt,
    required this.assets,
  });

  final String tagName;
  final String name;
  final String body;
  final String htmlUrl;
  final DateTime? publishedAt;
  final List<GithubAsset> assets;

  String get version =>
      tagName.startsWith('v') ? tagName.substring(1) : tagName;

  factory GithubRelease.fromJson(Map<String, dynamic> json) {
    final rawAssets = json['assets'];
    return GithubRelease(
      tagName: '${json['tag_name'] ?? ''}',
      name: '${json['name'] ?? json['tag_name'] ?? ''}',
      body: '${json['body'] ?? ''}',
      htmlUrl: '${json['html_url'] ?? ''}',
      publishedAt: DateTime.tryParse('${json['published_at'] ?? ''}'),
      assets: rawAssets is List
          ? [
              for (final item in rawAssets)
                if (item is Map)
                  GithubAsset.fromJson(Map<String, dynamic>.from(item)),
            ]
          : const [],
    );
  }
}

class GithubAsset {
  const GithubAsset({
    required this.name,
    required this.url,
    required this.size,
  });

  final String name;
  final String url;
  final int size;

  factory GithubAsset.fromJson(Map<String, dynamic> json) => GithubAsset(
    name: '${json['name'] ?? ''}',
    url: '${json['browser_download_url'] ?? ''}',
    size: (json['size'] as num?)?.toInt() ?? 0,
  );
}

class UpdateCheck {
  const UpdateCheck({
    required this.release,
    required this.asset,
    required this.checksums,
    required this.currentVersion,
    required this.latestVersion,
  });

  final GithubRelease release;
  final GithubAsset? asset;
  final GithubAsset? checksums;
  final String currentVersion;
  final String latestVersion;

  bool get hasUpdate => compareVersions(latestVersion, currentVersion) > 0;

  UpdatePlatform get platform {
    if (asset == null) return UpdatePlatform.unknown;
    final name = asset!.name;
    if (name.endsWith('-arm64-v8a.apk')) return UpdatePlatform.androidArm64;
    if (name.endsWith('-armeabi-v7a.apk')) return UpdatePlatform.androidArm;
    if (name.endsWith('-universal.apk')) return UpdatePlatform.androidUniversal;
    if (name.endsWith('-setup.exe') || name.endsWith('-windows-x64.zip')) {
      return UpdatePlatform.windows;
    }
    if (name.endsWith('.AppImage') ||
        name.endsWith('.deb') ||
        name.endsWith('.pkg.tar.zst') ||
        name.endsWith('-linux-amd64.zip')) {
      return UpdatePlatform.linux;
    }
    if (name.endsWith('-macos.zip')) return UpdatePlatform.macos;
    if (name.endsWith('.ipa')) return UpdatePlatform.ios;
    return UpdatePlatform.unknown;
  }

  String get platformLabel => switch (platform) {
    UpdatePlatform.androidArm64 => 'arm64-v8a',
    UpdatePlatform.androidArm => 'armeabi-v7a',
    UpdatePlatform.androidUniversal => 'universal',
    UpdatePlatform.windows => 'windows-x64',
    UpdatePlatform.linux => 'linux-amd64',
    UpdatePlatform.macos => 'macos',
    UpdatePlatform.ios => 'ios',
    UpdatePlatform.unknown => 'unknown',
  };
}

enum UpdatePlatform {
  androidArm64,
  androidArm,
  androidUniversal,
  windows,
  linux,
  macos,
  ios,
  unknown,
}

enum UpdateStage { downloading, verifying, installing }

enum UpdateInstallResult { started, permissionRequired, opened, restartRequired }

class UpdateException implements Exception {
  const UpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

GithubAsset? pickAsset(GithubRelease release, UpdatePlatform platform) {
  GithubAsset? bySuffix(String suffix) => _firstWhereOrNull(
    release.assets,
    (asset) => asset.name.endsWith(suffix),
  );

  return switch (platform) {
    UpdatePlatform.androidArm64 =>
      bySuffix('-arm64-v8a.apk') ?? bySuffix('-universal.apk'),
    UpdatePlatform.androidArm =>
      bySuffix('-armeabi-v7a.apk') ?? bySuffix('-universal.apk'),
    UpdatePlatform.androidUniversal =>
      bySuffix('-universal.apk') ?? bySuffix('-arm64-v8a.apk'),
    UpdatePlatform.windows =>
      bySuffix('-setup.exe') ?? bySuffix('-windows-x64.zip'),
    UpdatePlatform.linux =>
      bySuffix('-linux-amd64.AppImage') ??
          bySuffix('-linux-amd64.deb') ??
          bySuffix('-linux-amd64.pkg.tar.zst') ??
          bySuffix('-linux-amd64.zip'),
    UpdatePlatform.macos => bySuffix('-macos.zip'),
    UpdatePlatform.ios => bySuffix('.ipa'),
    UpdatePlatform.unknown => null,
  };
}

int compareVersions(String a, String b) {
  List<int> parse(String raw) {
    final core = raw
        .trim()
        .replaceFirst(RegExp(r'^[vV]'), '')
        .split('+')
        .first
        .split('-')
        .first;
    return [
      for (final part in core.split('.')) int.tryParse(part) ?? 0,
    ];
  }

  final left = parse(a);
  final right = parse(b);
  final count = math.max(left.length, right.length);
  for (var i = 0; i < count; i++) {
    final l = i < left.length ? left[i] : 0;
    final r = i < right.length ? right[i] : 0;
    final diff = l.compareTo(r);
    if (diff != 0) return diff;
  }
  final leftPre = a.contains('-');
  final rightPre = b.contains('-');
  if (leftPre != rightPre) return leftPre ? -1 : 1;
  return 0;
}

T? _firstWhereOrNull<T>(Iterable<T> values, bool Function(T) test) {
  for (final value in values) {
    if (test(value)) return value;
  }
  return null;
}
