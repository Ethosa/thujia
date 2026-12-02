import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:vpn_mastery/build_info.dart';
import 'package:vpn_mastery/features/vpn/awg_config.dart';
import 'package:vpn_mastery/features/vpn/mieru_config.dart';
import 'package:vpn_mastery/features/vpn/mihomo_config.dart';
import 'package:vpn_mastery/features/vpn/olcrtc_config.dart';
import 'package:vpn_mastery/features/vpn/csqtt_config.dart';
import 'package:vpn_mastery/features/vpn/openflux_config.dart';
import 'package:vpn_mastery/features/vpn/qwdtt_config.dart';
import 'package:vpn_mastery/features/vpn/singbox_config.dart';
import 'package:vpn_mastery/features/vpn/trusttunnel_config.dart';
import 'package:vpn_mastery/features/vpn/xray_config.dart';
import 'package:vpn_mastery/platform/vpn_engine.dart';
import 'package:vpn_mastery/platform/vpn_types.dart';
import 'package:vpn_mastery/platform/windows_host.dart';
import 'package:vpn_mastery/platform/windows_tun_traffic.dart';
import 'package:vpn_mastery/services/core_info.dart';
import 'package:vpn_mastery/utils/diag_log_tail.dart';
import 'package:vpn_mastery/services/adblock_catalog.dart';
import 'package:vpn_mastery/services/geo_route.dart';
import 'package:vpn_mastery/services/geodata_catalog.dart';
import 'package:vpn_mastery/services/ping_service.dart';
import 'package:vpn_mastery/services/speed_probe.dart';
import 'package:vpn_mastery/services/smart_connect/tunnel_verify.dart';
import 'package:vpn_mastery/services/through_http_probe.dart';
import 'package:vpn_mastery/services/through_probe_result.dart';
import 'package:vpn_mastery/services/tun_tech_options.dart';
import 'package:vpn_mastery/utils/tun_traffic_parse.dart';

/// Bundled sing-box + sidecars next to the Flutter runner.
/// Windows: Wintun TUN. Linux: kernel TUN (`/dev/net/tun` + CAP_NET_ADMIN).
class DesktopTunEngine implements VpnEngine {
  DesktopTunEngine();

  static const _maxLogLines = 4000;

  final _statusCtrl = StreamController<String>.broadcast();
  final _log = ListQueue<String>();
  String _status = 'disconnected';
  Process? _process;
  Process? _sidecar;
  Process? _adblockProc;
  String? _versionCache;
  final _sidecarVersions = <String, String>{};
  AboutInfo? _aboutCache;
  Future<AboutInfo>? _aboutInflight;
  Completer<void>? _exitWait;
  final _probeProcs = <Process>{};
  final _tempConfigDirs = <Directory>{};
  final _windowsTraffic = Platform.isWindows ? WindowsTunTraffic() : null;

  Directory get _exeDir => File(Platform.resolvedExecutable).parent;

  String get _sep => Platform.pathSeparator;

  String get _exeSuffix => Platform.isWindows ? '.exe' : '';

  File _bundled(String stem) {
    final name = '$stem$_exeSuffix';
    return _firstExisting([
      File('${_exeDir.path}$_sep$name'),
      File('${Directory.current.path}${_sep}windows${_sep}bin$_sep$name'),
      File('${Directory.current.path}${_sep}linux${_sep}bin$_sep$name'),
      File('${Directory.current.path}${_sep}bin$_sep$name'),
    ]);
  }

  File get _singBox => _bundled('sing-box');

  File get _wintun => _firstExisting([
    File('${_exeDir.path}${_sep}wintun.dll'),
    File('${Directory.current.path}${_sep}windows${_sep}bin${_sep}wintun.dll'),
    File('${Directory.current.path}${_sep}bin${_sep}wintun.dll'),
  ]);

  File get _xray => _bundled('xray');

  File get _mihomo => _bundled('mihomo');

  File get _awg => _firstExisting([_bundled('amneziawg-go'), _bundled('awg')]);

  File get _trusttunnel => _bundled('trusttunnel');

  File get _olcrtc => _bundled('olcrtc');

  File get _mieru => _bundled('mieru');

  File get _qwdtt => _bundled('qwdtt');

  File get _csqtt => _bundled('csqtt');
  File get _openflux => _bundled('openflux');

  File get _adblock => _bundled('thujia-adblock');

  File _firstExisting(List<File> files) {
    for (final f in files) {
      if (f.existsSync()) return f;
    }
    return files.first;
  }

  Directory get _workDir {
    final box = _singBox;
    if (box.existsSync()) return box.parent;
    return _exeDir;
  }

  void _setStatus(String value) {
    _status = value;
    if (!_statusCtrl.isClosed) _statusCtrl.add(value);
  }

  String _stamp(String level, String tag, String message) {
    final ts = DateTime.now().toIso8601String().substring(11, 23);
    return '$ts $level/$tag $message';
  }

  void _pushLog(String line) {
    // Keep one bad line from pinning a multi-megabyte string, and drop the
    // oldest entry in O(1) instead of shifting the whole 4000-line list on
    // every trace line.
    final text = line.trimRight();
    if (text.isEmpty) return;
    _log.add(text.length > 4000 ? '${text.substring(0, 4000)}…' : text);
    while (_log.length > _maxLogLines) {
      _log.removeFirst();
    }
  }

  @override
  Stream<String> get statusStream => _statusCtrl.stream;

  @override
  Future<bool> prepare() async {
    final box = _singBox;
    if (!box.existsSync()) {
      _pushLog(_stamp('E', 'tun', 'missing ${box.path}'));
      return false;
    }
    if (Platform.isWindows) {
      final tun = _wintun;
      if (!tun.existsSync()) {
        _pushLog(_stamp('E', 'tun', 'missing ${tun.path}'));
        return false;
      }
      _pushLog(_stamp('I', 'tun', 'engine=${box.path} wintun=${tun.path}'));
    } else {
      final tunDev = File('/dev/net/tun');
      if (!tunDev.existsSync()) {
        _pushLog(_stamp('E', 'tun', 'missing /dev/net/tun'));
        return false;
      }
      _pushLog(_stamp('I', 'tun', 'engine=${box.path} tun=/dev/net/tun'));
    }
    return true;
  }

  Future<bool> _hasTunPrivilege() async {
    if (Platform.isWindows) {
      try {
        final r = await Process.run('net', [
          'session',
        ], runInShell: false).timeout(const Duration(seconds: 2));
        return r.exitCode == 0;
      } catch (_) {
        return false;
      }
    }
    try {
      final id = await Process.run('id', [
        '-u',
      ]).timeout(const Duration(seconds: 2));
      if ('${id.stdout}'.trim() == '0') return true;
    } catch (_) {}
    try {
      final r = await Process.run('getcap', [
        _singBox.path,
      ]).timeout(const Duration(seconds: 2));
      final out = '${r.stdout}${r.stderr}'.toLowerCase();
      if (out.contains('cap_net_admin')) return true;
      return false;
    } catch (_) {
      // getcap missing — let sing-box try; it fails if TUN is denied.
      return true;
    }
  }

  @override
  Future<bool> requestNotificationPermission() async => true;

  @override
  Future<bool> areNotificationsEnabled() async => true;

  @override
  Future<void> openNotificationSettings() async {}

  @override
  Future<void> start({
    required String configJson,
    required String title,
    String coreId = 'singbox',
    String? text,
    String? stopLabel,
    String? subtext,
  }) async {
    await stop();
    if (!await prepare()) {
      throw StateError(
        Platform.isWindows
            ? 'sing-box.exe or wintun.dll is not next to the app'
            : 'sing-box is not next to the app (or /dev/net/tun is missing)',
      );
    }
    if (!await _hasTunPrivilege()) {
      throw StateError('needsAdministrator');
    }
    _pushLog(_stamp('I', 'tun', 'start core=$coreId title=$title'));
    _setStatus('connecting');

    try {
      switch (coreId) {
        case 'xray':
          final geoEnv = _xrayGeodataEnv();
          await _startSidecarExe(
            _xray,
            ['run', '-c', await _writeTemp('thujia-xray.json', configJson)],
            tag: 'xray',
            environment: geoEnv,
            waitSocksPort: XrayConfigBuilder.socksListenPort,
            waitTimeout: const Duration(seconds: 8),
          );
          await _startSingbox(
            await _tunOverSocks(XrayConfigBuilder.socksListenPort, configJson),
          );
        case 'olcrtc':
          final yaml = OlcrtcConfigBuilder.toCliYaml(configJson);
          await _startSidecarExe(
            _olcrtc,
            [await _writeTemp('thujia-olcrtc.yaml', yaml)],
            tag: 'olcrtc',
            waitSocksPort: OlcrtcConfigBuilder.socksPort,
            waitTimeout: const Duration(seconds: 60),
          );
          await _startSingbox(
            await _tunOverSocks(OlcrtcConfigBuilder.socksPort, configJson),
          );
        case 'mieru':
          await _startMieru(configJson);
          await _startSingbox(
            await _tunOverSocks(
              MieruConfigBuilder.socksPort,
              configJson,
              tcpOnly: true,
            ),
          );
        case 'qwdtt':
          await _startQwdtt(configJson);
          await _startSingbox(
            await _tunOverSocks(
              QwdttConfigBuilder.socksPort,
              configJson,
              tcpOnly: true,
            ),
          );
        case 'csqtt':
          await _startCsqtt(configJson);
          await _startSingbox(
            await _tunOverSocks(
              CsqttConfigBuilder.socksPort,
              configJson,
              tcpOnly: true,
            ),
          );
        case 'openflux':
          final openfluxSocks = await _startOpenflux(configJson);
          await _startSingbox(await _tunOverSocks(openfluxSocks, configJson));
        case 'amneziaWg':
          await _startAwg(configJson);
        case 'trusttunnel':
          await _startSidecarExe(
            _trusttunnel,
            ['--config', await _writeTemp('thujia-tt.toml', configJson)],
            tag: 'trusttunnel',
            waitSocksPort: TrustTunnelConfigBuilder.socksListenPort,
            waitTimeout: const Duration(seconds: 8),
          );
          await _startSingbox(
            await _tunOverSocks(
              TrustTunnelConfigBuilder.socksListenPort,
              configJson,
            ),
          );
        case 'mihomo':
          final cleaned = MihomoConfigBuilder.stripClientKeysJson(configJson);
          await _copyGeodataTo(_workDir);
          await _startSidecarExe(
            _mihomo,
            [
              '-d',
              _workDir.path,
              '-f',
              await _writeTemp('thujia-mihomo.json', cleaned),
            ],
            tag: 'mihomo',
            waitSocksPort: MihomoConfigBuilder.socksPort,
            waitTimeout: const Duration(seconds: 8),
          );
          await _startSingbox(
            await _tunOverSocks(
              MihomoConfigBuilder.socksPort,
              cleaned,
              tcpOnly: !MihomoConfigBuilder.supportsUdpRelay(cleaned),
            ),
          );
        default:
          await _startNativeSingbox(configJson);
      }

      if (_status == 'disconnected' ||
          (coreId == 'amneziaWg' ? _sidecar == null : _process == null)) {
        throw StateError('$coreId exited during startup');
      }
      _setStatus('connected');
      _pushLog(_stamp('I', 'tun', 'TUN up (core=$coreId)'));
    } catch (error) {
      _pushLog(_stamp('E', 'tun', 'start failed: $error'));
      await stop();
      rethrow;
    }
  }

  Future<String> _tunOverSocks(
    int socksPort,
    String sidecarJson, {
    bool tcpOnly = false,
  }) async {
    final hosts = SingboxConfigBuilder.protectHostsFromProxyConfig(sidecarJson);
    final resolved = await SingboxConfigBuilder.resolveProtectHosts(hosts);
    if (resolved.isNotEmpty) {
      _pushLog(_stamp('I', 'tun', 'protect hosts=${resolved.join(',')}'));
    }
    final mitm = !tcpOnly && await _startAdblockIfNeeded(socksPort);
    return SingboxConfigBuilder.tunOverSocks(
      socksPort: socksPort,
      tech: TunTechOptions.current,
      route: RoutePolicy.current,
      protectHosts: resolved,
      tcpOnly: tcpOnly,
      youtubeMitm: mitm,
    );
  }

  Future<void> _startNativeSingbox(String configJson) async {
    var json = configJson;
    if (await _startAdblockIfNeeded(AdblockNetwork.mitmUpstreamPort)) {
      var proxyTag = 'proxy';
      try {
        final decoded = jsonDecode(configJson);
        if (decoded is Map && decoded['route'] is Map) {
          final fin = '${(decoded['route'] as Map)['final'] ?? ''}';
          if (fin.isNotEmpty && fin != 'direct') proxyTag = fin;
        }
      } catch (_) {}
      json = SingboxConfigBuilder.injectYoutubeMitmJson(
        json,
        nativeCore: true,
        proxyTag: proxyTag,
      );
    }
    await _startSingbox(json);
  }

  Directory get _adblockCaDir {
    if (Platform.isWindows) {
      final local = Platform.environment['LOCALAPPDATA']?.trim();
      if (local != null && local.isNotEmpty) {
        return Directory('$local${_sep}Thujia${_sep}adblock-ca');
      }
    }
    final home = Platform.environment['HOME'] ?? Directory.systemTemp.path;
    return Directory(
      '$home$_sep.local${_sep}share${_sep}thujia${_sep}adblock-ca',
    );
  }

  Future<bool> _startAdblockIfNeeded(int socksPort) async {
    if (!RoutePolicy.current.hasAdblock) return false;
    if (!_adblock.existsSync()) {
      _pushLog(_stamp('E', 'adblock', 'missing ${_adblock.path}'));
      return false;
    }
    final ca = _adblockCaDir;
    await ca.create(recursive: true);
    final install = await Process.run(_adblock.path, [
      '-ca-dir',
      ca.path,
      '-install-ca',
    ]);
    if (install.exitCode != 0) {
      _pushLog(
        _stamp(
          'E',
          'adblock',
          'ca install failed: ${install.stderr} ${install.stdout}',
        ),
      );
      return false;
    }
    _pushLog(_stamp('I', 'adblock', 'ca ok socks=127.0.0.1:$socksPort'));
    final proc = await Process.start(
      _adblock.path,
      [
        '-ca-dir',
        ca.path,
        '-listen',
        '127.0.0.1:${AdblockNetwork.mitmListenPort}',
        '-socks',
        '127.0.0.1:$socksPort',
      ],
      workingDirectory: _adblock.parent.path,
      runInShell: false,
    );
    await _adopt(proc);
    _adblockProc = proc;
    _pipe(proc, 'adblock');
    unawaited(
      proc.exitCode.then((code) {
        _pushLog(_stamp('I', 'adblock', 'exit=$code'));
        if (_adblockProc == proc) _adblockProc = null;
      }),
    );
    final deadline = DateTime.now().add(const Duration(seconds: 4));
    Object? last;
    while (DateTime.now().isBefore(deadline)) {
      if (_adblockProc != proc) {
        throw StateError('adblock exited immediately');
      }
      try {
        final socket = await Socket.connect(
          '127.0.0.1',
          AdblockNetwork.mitmListenPort,
          timeout: const Duration(milliseconds: 250),
        );
        await socket.close();
        _pushLog(
          _stamp(
            'I',
            'adblock',
            'TLS 127.0.0.1:${AdblockNetwork.mitmListenPort} ready',
          ),
        );
        return true;
      } catch (e) {
        last = e;
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    }
    try {
      proc.kill();
    } catch (_) {}
    _adblockProc = null;
    _pushLog(_stamp('E', 'adblock', 'listen not ready: $last'));
    return false;
  }

  /// Windows TEMP is already per-user. On Linux/macOS /tmp is shared, so
  /// sidecar homes (credentials, sockets) go to a user-only directory.
  String _privateRuntimeDir() {
    if (Platform.isWindows) return Directory.systemTemp.path;
    final env = Platform.environment;
    final runtime = env['XDG_RUNTIME_DIR'];
    if (runtime != null &&
        runtime.isNotEmpty &&
        Directory(runtime).existsSync()) {
      return '$runtime${_sep}thujia';
    }
    final home = env['HOME'];
    if (home != null && home.isNotEmpty) return '$home$_sep.cache${_sep}thujia';
    return Directory.systemTemp.path;
  }

  Future<String> _writeTemp(String name, String body) async {
    final dir = await Directory.systemTemp.createTemp('thujia-config-');
    _tempConfigDirs.add(dir);
    final file = File('${dir.path}$_sep$name');
    try {
      await File(
        '${dir.path}${_sep}owner.txt',
      ).writeAsString(Platform.resolvedExecutable);
      await file.writeAsString(body);
      if (!Platform.isWindows) {
        await Process.run('chmod', ['700', dir.path]);
      }
      return file.path;
    } catch (_) {
      _tempConfigDirs.remove(dir);
      await dir.delete(recursive: true);
      rethrow;
    }
  }

  Future<void> _clearTempConfigs() async {
    if (_process != null || _sidecar != null || _probeProcs.isNotEmpty) return;
    for (final dir in List<Directory>.from(_tempConfigDirs)) {
      try {
        await dir.delete(recursive: true);
        _tempConfigDirs.remove(dir);
      } on FileSystemException {
        // Windows may still hold a config briefly after the process exits.
      }
    }
  }

  Future<void> _copyGeodataTo(Directory dir) async {
    final srcDir = GeodataCatalog.datDir;
    if (srcDir == null || srcDir.isEmpty) return;
    await dir.create(recursive: true);
    for (final name in const ['geoip.dat', 'geosite.dat']) {
      final src = File('$srcDir$_sep$name');
      if (!src.existsSync() || src.lengthSync() <= 0) continue;
      final dest = File('${dir.path}$_sep$name');
      if (dest.existsSync() && dest.lengthSync() >= src.lengthSync()) continue;
      await src.copy(dest.path);
    }
  }

  Future<void> _startSingbox(String configJson) async {
    final cleaned = SingboxConfigBuilder.stripClientKeys(configJson);
    final cfg = await _writeTemp('thujia-singbox.json', cleaned);
    _pushLog(_stamp('I', 'tun', 'sing-box cfg=$cfg'));
    final proc = await Process.start(
      _singBox.path,
      ['run', '-c', cfg],
      workingDirectory: _workDir.path,
      runInShell: false,
    );
    await _adopt(proc);
    _process = proc;
    _exitWait = Completer<void>();
    _pipe(proc, 'sing-box');
    unawaited(
      proc.exitCode.then((code) {
        _pushLog(_stamp('I', 'tun', 'sing-box exit=$code'));
        if (_process == proc) {
          final wasConnected = _status == 'connected';
          _process = null;
          if (_status != 'disconnected') _setStatus('disconnected');
          if (wasConnected) _stopAfterUnexpectedExit();
        }
        final wait = _exitWait;
        if (wait != null && !wait.isCompleted) wait.complete();
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (_process != proc) {
      throw StateError('sing-box exited immediately');
    }
  }

  Map<String, String> _xrayGeodataEnv() {
    final dir = GeodataCatalog.datDir;
    if (dir == null || dir.isEmpty) return const {};
    return {'XRAY_LOCATION_ASSET': dir};
  }

  Future<void> _startSidecarExe(
    File exe,
    List<String> args, {
    required String tag,
    Map<String, String>? environment,
    String? workingDirectory,
    int? waitSocksPort,
    Duration waitTimeout = const Duration(milliseconds: 350),
  }) async {
    if (!exe.existsSync()) {
      final name = exe.uri.pathSegments.isEmpty
          ? exe.path
          : exe.uri.pathSegments.last;
      throw StateError('sidecarMissing:$name');
    }
    if (waitSocksPort != null && await _isLocalPortOpen(waitSocksPort)) {
      throw StateError('$tag SOCKS port $waitSocksPort is already in use');
    }
    _pushLog(_stamp('I', tag, 'start ${exe.path} ${_redactSidecarArgs(args)}'));
    final proc = await Process.start(
      exe.path,
      args,
      workingDirectory: workingDirectory ?? exe.parent.path,
      environment: environment,
      includeParentEnvironment: true,
      runInShell: false,
    );
    await _adopt(proc);
    _sidecar = proc;
    _pipe(proc, tag);
    unawaited(
      proc.exitCode.then((code) {
        _pushLog(_stamp('I', tag, 'exit=$code'));
        if (_sidecar == proc) {
          final wasConnected = _status == 'connected';
          _sidecar = null;
          if (_status != 'disconnected') _setStatus('disconnected');
          if (wasConnected) _stopAfterUnexpectedExit();
        }
      }),
    );
    try {
      if (waitSocksPort != null) {
        await _waitForLocalPort(
          proc,
          waitSocksPort,
          tag: tag,
          timeout: waitTimeout,
        );
      } else {
        await Future<void>.delayed(waitTimeout);
        if (_sidecar != proc) {
          throw StateError('$tag exited immediately');
        }
      }
    } catch (e) {
      try {
        proc.kill();
      } catch (_) {}
      if (_sidecar == proc) _sidecar = null;
      rethrow;
    }
  }

  String _redactSidecarArgs(List<String> args) {
    const hideAfter = {'-password', '-vk', '--config'};
    final out = <String>[];
    var hideNext = false;
    for (final arg in args) {
      if (hideNext) {
        out.add('***');
        hideNext = false;
        continue;
      }
      if (hideAfter.contains(arg.toLowerCase())) {
        hideNext = true;
      }
      out.add(arg);
    }
    return out.join(' ');
  }

  Future<Directory> _ensureSidecarHome(String name) async {
    final dir = Directory('${_privateRuntimeDir()}$_sep$name');
    if (FileSystemEntity.isLinkSync(dir.path)) {
      throw StateError('refusing symlinked sidecar home ${dir.path}');
    }
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    if (!Platform.isWindows) {
      await Process.run('chmod', ['700', dir.path]);
    }
    await File(
      '${dir.path}${_sep}owner.txt',
    ).writeAsString(Platform.resolvedExecutable);
    return dir;
  }

  Future<void> _waitForLocalPort(
    Process proc,
    int port, {
    required String tag,
    required Duration timeout,
  }) async {
    final deadline = DateTime.now().add(timeout);
    Object? last;
    while (DateTime.now().isBefore(deadline)) {
      if (_sidecar != proc) {
        throw StateError('$tag exited before SOCKS was up');
      }
      try {
        final socket = await Socket.connect(
          '127.0.0.1',
          port,
          timeout: const Duration(milliseconds: 250),
        );
        await socket.close();
        _pushLog(_stamp('I', tag, 'SOCKS 127.0.0.1:$port ready'));
        return;
      } catch (e) {
        last = e;
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
    throw StateError('$tag SOCKS 127.0.0.1:$port not ready: $last');
  }

  Future<bool> _isLocalPortOpen(int port) async {
    try {
      final socket = await Socket.connect(
        '127.0.0.1',
        port,
        timeout: const Duration(milliseconds: 250),
      );
      await socket.close();
      return true;
    } on SocketException {
      return false;
    } on TimeoutException {
      return false;
    }
  }

  Future<void> _startMieru(String configJson) async {
    final cleaned = SingboxConfigBuilder.stripClientKeys(configJson);
    final home = await _ensureSidecarHome('thujia-mieru');
    final cfg = await _writeTemp('mieru_client.json', cleaned);
    await _startSidecarExe(
      _mieru,
      const ['run'],
      tag: 'mieru',
      environment: {'MIERU_CONFIG_JSON_FILE': cfg, 'HOME': home.path},
      workingDirectory: home.path,
      waitSocksPort: MieruConfigBuilder.socksPort,
      waitTimeout: const Duration(seconds: 20),
    );
  }

  Future<void> _startQwdtt(String configJson) async {
    final decoded = jsonDecode(configJson);
    if (decoded is! Map) {
      throw StateError('qWDTT config is not JSON');
    }
    final map = Map<String, dynamic>.from(decoded);
    final peer = '${map['peer'] ?? ''}'.trim();
    final hashes = '${map['hashes'] ?? ''}'.trim();
    final password = '${map['password'] ?? ''}'.trim();
    final workers = map['workers'] is int
        ? map['workers'] as int
        : int.tryParse('${map['workers'] ?? ''}') ?? 16;
    if (peer.isEmpty || hashes.isEmpty || password.isEmpty) {
      throw StateError('qWDTT needs peer, hashes and password');
    }
    final socks = map['socks_port'] is int
        ? map['socks_port'] as int
        : int.tryParse('${map['socks_port'] ?? ''}') ??
              QwdttConfigBuilder.socksPort;
    final udp = map['udp_listen_port'] is int
        ? map['udp_listen_port'] as int
        : int.tryParse('${map['udp_listen_port'] ?? ''}') ??
              QwdttConfigBuilder.udpPortForSocks(socks);
    final home = await _ensureSidecarHome('thujia-qwdtt');
    await _startSidecarExe(
      _qwdtt,
      QwdttConfigBuilder.cliArgs(
        peer: peer,
        hashes: hashes,
        password: password,
        workers: workers,
        socksListenPort: socks,
        udpListenPort: udp,
      ),
      tag: 'qwdtt',
      environment: {'HOME': home.path},
      workingDirectory: home.path,
      waitSocksPort: socks,
      waitTimeout: const Duration(seconds: 45),
    );
  }

  Future<void> _startCsqtt(String configJson) async {
    final decoded = jsonDecode(configJson);
    if (decoded is! Map) {
      throw StateError('CSQTT config is not JSON');
    }
    final map = Map<String, dynamic>.from(decoded);
    final peer = '${map['peer'] ?? ''}'.trim();
    final hashes = '${map['hashes'] ?? ''}'.trim();
    final password = '${map['password'] ?? ''}'.trim();
    final workers = map['workers'] is int
        ? map['workers'] as int
        : int.tryParse('${map['workers'] ?? ''}') ?? 18;
    if (peer.isEmpty || hashes.isEmpty || password.isEmpty) {
      throw StateError('CSQTT needs peer, hashes and password');
    }
    final socks = map['socks_port'] is int
        ? map['socks_port'] as int
        : int.tryParse('${map['socks_port'] ?? ''}') ??
              CsqttConfigBuilder.socksPort;
    final udp = map['udp_listen_port'] is int
        ? map['udp_listen_port'] as int
        : int.tryParse('${map['udp_listen_port'] ?? ''}') ??
              CsqttConfigBuilder.udpPortForSocks(socks);
    final home = await _ensureSidecarHome('thujia-csqtt');
    await _startSidecarExe(
      _csqtt,
      CsqttConfigBuilder.cliArgs(
        peer: peer,
        hashes: hashes,
        password: password,
        workers: workers,
        socksListenPort: socks,
        udpListenPort: udp,
      ),
      tag: 'csqtt',
      environment: {'HOME': home.path},
      workingDirectory: home.path,
      waitSocksPort: socks,
      waitTimeout: const Duration(seconds: 45),
    );
  }

  Future<int> _startOpenflux(String configJson) async {
    final decoded = jsonDecode(configJson);
    if (decoded is! Map) {
      throw StateError('OpenFlux config is not JSON');
    }
    final map = Map<String, dynamic>.from(decoded);
    final secret = '${map['secret'] ?? ''}'.trim();
    if (secret.length < 16) {
      throw StateError('OpenFlux secret is too short');
    }
    final socks = map['socks_port'] is int
        ? map['socks_port'] as int
        : int.tryParse('${map['socks_port'] ?? ''}') ??
              OpenfluxConfigBuilder.socksPort;
    final context = '${map['context'] ?? 'http://openflux'}'.trim();
    final codec = '${map['codec'] ?? 'batched'}'.trim();
    final home = await _ensureSidecarHome('thujia-openflux');
    final secretPath = await _writeTemp('openflux-secret.txt', secret);
    final confPath = await _writeTemp(
      'thujia-openflux.conf',
      OpenfluxConfigBuilder.renderConf(
        configJson: configJson,
        secretPath: secretPath,
        socksListenPort: socks,
      ),
    );
    await _startSidecarExe(
      _openflux,
      OpenfluxConfigBuilder.cliArgs(
        confPath: confPath,
        secretPath: secretPath,
        context: context,
        socksListenPort: socks,
        codec: codec,
      ),
      tag: 'openflux',
      environment: {'HOME': home.path},
      workingDirectory: home.path,
      waitSocksPort: socks,
      waitTimeout: const Duration(seconds: 30),
    );
    _pushLog(
      _stamp('I', 'openflux', 'SOCKS ready; checking encrypted exit path'),
    );
    int? verifiedMs;
    for (var attempt = 0; attempt < 2 && verifiedMs == null; attempt++) {
      try {
        verifiedMs = await socks5HttpLatencyMs(
          proxyHost: '127.0.0.1',
          proxyPort: socks,
          url: kSmartVerifyUrl,
          timeout: const Duration(seconds: 6),
        );
      } catch (_) {}
    }
    if (verifiedMs == null) {
      _pushLog(
        _stamp(
          'E',
          'openflux',
          'SOCKS opened, but HTTPS 204 through the exit failed',
        ),
      );
      throw StateError('OpenFlux exit did not pass HTTPS through SOCKS');
    }
    _pushLog(_stamp('I', 'openflux', 'exit verified in $verifiedMs ms'));
    return socks;
  }

  Future<void> _startAwg(String configJson) async {
    final decoded = jsonDecode(configJson);
    final conf = decoded is Map
        ? '${decoded['awg_conf'] ?? configJson}'
        : configJson;
    final path = await _writeTemp('thujia-awg.conf', conf);
    final exe = _awg;
    if (!exe.existsSync()) {
      throw StateError(
        'no amneziawg-go sidecar; real AWG requires amneziawg-go.exe',
      );
    }
    _pushLog(
      _stamp(
        'W',
        'awg',
        'native TUN — split/adblock/geo domain rules are not applied',
      ),
    );
    await _startSidecarExe(exe, ['-c', path], tag: 'awg');
  }

  /// Windows: tie the child to the app's kill-on-close job object.
  Future<void> _adopt(Process proc) async {
    if (!Platform.isWindows) return;
    if (!await WindowsHost.adoptProcess(proc.pid)) {
      _pushLog(
        _stamp('W', 'supervisor', 'job object: pid ${proc.pid} not adopted'),
      );
    }
  }

  void _pipe(Process proc, String tag) {
    void listen(Stream<List<int>> source) {
      source
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen(
            (line) {
              final text = line.trimRight();
              if (text.isNotEmpty) _pushLog(_stamp('I', tag, text));
            },
            onError: (Object error) {
              _pushLog(_stamp('W', tag, 'log stream error: $error'));
            },
          );
    }

    listen(proc.stdout);
    listen(proc.stderr);
  }

  void _stopAfterUnexpectedExit() {
    unawaited(
      stop().catchError((Object error) {
        _pushLog(_stamp('E', 'tun', 'cleanup failed: $error'));
      }),
    );
  }

  Future<void>? _stopping;

  /// Overlapping calls share one stop, so status and temp cleanup never race.
  @override
  Future<void> stop() => _stopping ??= _stopBody().whenComplete(() {
    _stopping = null;
  });

  Future<void> _stopBody() async {
    _pushLog(_stamp('I', 'tun', 'stop'));
    final tun = _process;
    final side = _sidecar;
    final ads = _adblockProc;
    _process = null;
    _sidecar = null;
    _adblockProc = null;
    await Future.wait([
      for (final proc in [tun, side, ads])
        if (proc != null) _terminate(proc),
    ]);
    _setStatus('disconnected');
    _windowsTraffic?.reset();
    await _clearTempConfigs();
  }

  /// SIGTERM (TUN cores restore routes on it), then SIGKILL after 4 s.
  /// On Windows kill() is already TerminateProcess.
  Future<void> _terminate(Process proc) async {
    try {
      proc.kill();
    } catch (_) {}
    try {
      await proc.exitCode.timeout(const Duration(seconds: 4));
    } catch (_) {
      try {
        proc.kill(ProcessSignal.sigkill);
      } catch (_) {}
      try {
        await proc.exitCode.timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
  }

  String _deviceName() {
    if (Platform.isWindows) {
      final name = Platform.environment['COMPUTERNAME']?.trim();
      if (name != null && name.isNotEmpty) return name;
      return 'Windows';
    }
    final host =
        Platform.environment['HOSTNAME']?.trim() ??
        Platform.environment['HOST']?.trim();
    if (host != null && host.isNotEmpty) return host;
    return Platform.localHostname;
  }

  String _sidecarVersionFile(File exe) {
    final name = exe.uri.pathSegments.isEmpty
        ? exe.path
        : exe.uri.pathSegments.last;
    final stem = name.contains('.')
        ? name.substring(0, name.lastIndexOf('.'))
        : name;
    return '${exe.parent.path}$_sep$stem.version.txt';
  }

  String? _tryReadVersionTxt(File exe) {
    try {
      final file = File(_sidecarVersionFile(exe));
      if (!file.existsSync()) return null;
      final text = file.readAsStringSync().trim();
      if (text.isEmpty) return null;
      return text
          .split('\n')
          .firstWhere((e) => e.trim().isNotEmpty, orElse: () => text)
          .trim();
    } catch (_) {
      return null;
    }
  }

  Future<String> _sidecarVersion(File exe, List<String> args) async {
    final cached = _sidecarVersions[exe.path];
    if (cached != null) return cached;
    if (!exe.existsSync()) {
      _sidecarVersions[exe.path] = '—';
      return '—';
    }
    final fromFile = _tryReadVersionTxt(exe);
    if (fromFile != null && fromFile.isNotEmpty) {
      _sidecarVersions[exe.path] = fromFile;
      return fromFile;
    }
    final probed = await _probeVersion(exe, args);
    _sidecarVersions[exe.path] = probed;
    return probed;
  }

  /// Fallback when `*.version.txt` is missing. Timeout is on CreateProcess
  /// itself — Defender often stalls there longer than `exitCode`.
  Future<String> _probeVersion(File exe, List<String> args) async {
    final started = Process.start(
      exe.path,
      args,
      workingDirectory: exe.parent.path,
      runInShell: false,
    );
    Process? proc;
    try {
      proc = await started.timeout(const Duration(milliseconds: 400));
    } on TimeoutException {
      unawaited(
        started.then((p) {
          try {
            p.kill();
          } catch (_) {}
        }),
      );
      return 'bundled';
    } catch (_) {
      return 'bundled';
    }
    final buf = StringBuffer();
    void take(List<int> data) {
      buf.write(utf8.decode(data, allowMalformed: true));
    }

    proc.stdout.listen(take);
    proc.stderr.listen(take);
    try {
      await proc.exitCode.timeout(const Duration(milliseconds: 600));
    } catch (_) {
      try {
        proc.kill();
      } catch (_) {}
    }
    final line = buf
        .toString()
        .trim()
        .split(RegExp(r'[\r\n]+'))
        .map((e) => e.trim())
        .firstWhere((e) => e.isNotEmpty, orElse: () => '');
    return line.isEmpty ? 'bundled' : line;
  }

  @override
  Future<void> updateNotification({
    required String title,
    String? text,
    String? subtext,
    int? pingMs,
    String? coreId,
    int? connectedAtMs,
  }) async {}

  @override
  Future<void> showVpnAlert({
    required String title,
    required String text,
  }) async {
    await WindowsHost.showTrayToast(title: title, text: text);
  }

  @override
  Future<void> cancelVpnAlert() async {}

  @override
  Future<String> status() async => _status;

  @override
  Future<String> version() async {
    if (_versionCache != null) return _versionCache!;
    final ver = await _sidecarVersion(_singBox, ['version']);
    _versionCache = ver == '—' ? 'missing' : ver;
    return _versionCache!;
  }

  @override
  Future<AboutInfo> aboutInfo() {
    if (_aboutCache != null) return Future<AboutInfo>.value(_aboutCache);
    return _aboutInflight ??= _loadAbout().whenComplete(() {
      _aboutInflight = null;
    });
  }

  Future<AboutInfo> _loadAbout() async {
    final versions = await Future.wait([
      _sidecarVersion(_singBox, ['version']),
      _sidecarVersion(_xray, ['version']),
      _sidecarVersion(_mihomo, ['-v']),
      _sidecarVersion(_awg, ['--version']),
      _sidecarVersion(_trusttunnel, ['--version']),
      _sidecarVersion(_olcrtc, ['version']),
    ]);
    final singbox = versions[0];
    final osLabel = Platform.isWindows ? 'Windows' : 'Linux';
    final cores =
        'sing-box · Xray · Mihomo · AWG · TrustTunnel · olcRTC · Mieru · qWDTT · CSQTT · OpenFlux';
    final processes = Platform.isWindows
        ? 'thujia · sing-box.exe · xray.exe · mihomo.exe · amneziawg-go.exe · trusttunnel.exe · olcrtc.exe · mieru.exe · qwdtt.exe · csqtt.exe · openflux.exe'
        : 'thujia · sing-box · xray · mihomo · olcrtc · mieru · qwdtt · csqtt · openflux';
    final info = AboutInfo(
      appName: 'Thujia',
      packageName: 'com.vpnmastery.vpn_mastery',
      versionName: BuildInfo.versionName,
      versionCode: BuildInfo.versionCode,
      libboxVersion: singbox,
      singboxVersion: singbox,
      xrayVersion: versions[1],
      mihomoVersion: versions[2],
      awgVersion: versions[3],
      trusttunnelVersion: versions[4],
      olcrtcVersion: versions[5],
      androidSdk: '—',
      androidRelease: osLabel,
      device: _deviceName(),
      abi: '$osLabel-${Platform.operatingSystemVersion}',
      abis: Platform.operatingSystem,
      cores: cores,
      protocols:
          'VLESS · VMess · Trojan · SS · SOCKS5 · HTTP CONNECT · HY2 · WG · Naive · AnyTLS · TUIC · AWG · TrustTunnel · olcRTC · Mieru · qWDTT · CSQTT · OpenFlux',
      processes: processes,
    );
    _aboutCache = info;
    return info;
  }

  @override
  Future<List<InstalledAppInfo>> listInstalledApps() async {
    if (Platform.isLinux) {
      return _listLinuxProcesses();
    }
    try {
      final r = await Process.run('powershell', const [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        'Get-Process | Where-Object { \$_.MainModule } | '
            'Select-Object -ExpandProperty ProcessName -Unique | Sort-Object',
      ], runInShell: false).timeout(const Duration(seconds: 8));
      final lines = r.stdout is String
          ? r.stdout as String
          : utf8.decode((r.stdout as List<int>? ?? const []));
      final uniq = <String>{};
      final apps = <InstalledAppInfo>[];
      for (final line in lines.split(RegExp(r'[\r\n]+'))) {
        var name = line.trim();
        if (name.isEmpty) continue;
        if (!name.toLowerCase().endsWith('.exe')) name = '$name.exe';
        if (!uniq.add(name.toLowerCase())) continue;
        apps.add(InstalledAppInfo(packageName: name, label: name));
      }
      apps.sort(
        (a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
      );
      return apps;
    } catch (_) {
      return const [];
    }
  }

  Future<List<InstalledAppInfo>> _listLinuxProcesses() async {
    try {
      final r = await Process.run('ps', const [
        '-eo',
        'comm=',
      ]).timeout(const Duration(seconds: 5));
      final lines = r.stdout is String
          ? r.stdout as String
          : utf8.decode((r.stdout as List<int>? ?? const []));
      final uniq = <String>{};
      final apps = <InstalledAppInfo>[];
      for (final line in lines.split(RegExp(r'[\r\n]+'))) {
        final name = line.trim();
        if (name.isEmpty || name.startsWith('[')) continue;
        if (!uniq.add(name)) continue;
        apps.add(InstalledAppInfo(packageName: name, label: name));
      }
      apps.sort(
        (a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
      );
      return apps;
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<Uint8List?> getAppIcon(String packageName) async => null;

  Directory get _logsDir {
    if (Platform.isWindows) {
      final local = Platform.environment['LOCALAPPDATA'];
      final root = (local != null && local.isNotEmpty)
          ? local
          : Directory.systemTemp.path;
      return Directory('$root${_sep}Thujia${_sep}logs');
    }
    final xdg = Platform.environment['XDG_DATA_HOME']?.trim();
    final home =
        Platform.environment['HOME']?.trim() ?? Directory.systemTemp.path;
    final root = (xdg != null && xdg.isNotEmpty)
        ? xdg
        : '$home$_sep.local${_sep}share';
    return Directory('$root${_sep}thujia${_sep}logs');
  }

  String _diagFileName() {
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return 'thujia_diag_${n.year}${two(n.month)}${two(n.day)}_'
        '${two(n.hour)}${two(n.minute)}${two(n.second)}.txt';
  }

  Future<Directory> _ensureLogsDir() async {
    final dir = _logsDir;
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  @override
  Future<String> getDiagLogs() async => _log.join('\n');

  @override
  Future<String> getDiagLogTail([int maxLines = 300]) async =>
      joinLogTail(_log, maxLines: maxLines);

  @override
  Future<void> clearDiagLogs() async {
    _log.clear();
  }

  @override
  Future<String> exportDiagLogs() async {
    final dir = await _ensureLogsDir();
    final text = await getDiagLogs();
    final stamp = File('${dir.path}$_sep${_diagFileName()}');
    final latest = File('${dir.path}${_sep}thujia.log');
    await stamp.writeAsString(text);
    await latest.writeAsString(text);
    return stamp.path;
  }

  @override
  Future<String> shareDiagLogs() async {
    // File is revealed from diagnostics_page via SHOpenFolderAndSelectItems.
    // Do not spawn explorer.exe here — a bare explorer process restarts the
    // shell and duplicates the tray icon.
    return exportDiagLogs();
  }

  @override
  Future<void> probeStop() async {
    final procs = List<Process>.from(_probeProcs);
    _probeProcs.clear();
    for (final p in procs) {
      try {
        p.kill();
      } catch (_) {}
    }
    await Future.wait([
      for (final p in procs)
        p.exitCode.timeout(const Duration(seconds: 2)).catchError((_) => -1),
    ]);
    await _clearTempConfigs();
  }

  @override
  Future<void> openUri(String uri) async {
    final target = Uri.tryParse(uri);
    if (target == null ||
        (target.scheme != 'http' && target.scheme != 'https') ||
        target.host.isEmpty) {
      throw ArgumentError.value(uri, 'uri', 'Expected an HTTP(S) URL');
    }
    if (Platform.isWindows) {
      await WindowsHost.openUri(uri);
      return;
    }
    await Process.start('xdg-open', [uri], runInShell: false);
  }

  @override
  Future<ThroughProbeResult> urlTestThrough({
    required String coreId,
    required String configJson,
    required String url,
    int listenPort = 18765,
    bool measureSpeed = false,
    bool measureLatency = true,
    bool useLiveInbound = false,
  }) async {
    if (!measureLatency && !measureSpeed) return const ThroughProbeResult();
    if (useLiveInbound && listenPort <= 0) {
      return probeThroughDirectHttp(
        url: url,
        measureLatency: measureLatency,
        measureSpeed: measureSpeed,
      );
    }
    if (coreId == 'awg' || coreId == 'amneziaWg') {
      return _urlTestAwgNative(
        configJson: configJson,
        url: url,
        measureLatency: measureLatency,
        measureSpeed: measureSpeed,
      );
    }
    if (useLiveInbound) {
      final up = await _waitLocalPort(
        listenPort,
        timeout: Platform.isWindows
            ? const Duration(milliseconds: 800)
            : const Duration(milliseconds: 400),
      );
      if (!up) return const ThroughProbeResult();
      return probeThroughLocalHttp(
        url: url,
        listenPort: listenPort,
        measureLatency: measureLatency,
        measureSpeed: measureSpeed,
      );
    }
    final xray = coreId == 'xray';
    final exe = xray ? _xray : _singBox;
    if (!exe.existsSync()) return const ThroughProbeResult();
    if (await _isLocalPortOpen(listenPort)) return const ThroughProbeResult();
    final cleaned = xray
        ? configJson
        : SingboxConfigBuilder.stripClientKeys(configJson);
    final readyTimeout = Platform.isWindows
        ? const Duration(milliseconds: 4000)
        : const Duration(milliseconds: 1500);
    const httpTimeout = Duration(seconds: 8);
    const attempts = 2;
    for (var attempt = 0; attempt < attempts; attempt++) {
      final cfg = await _writeTemp(
        xray
            ? 'thujia-probe-xray-$listenPort-$attempt.json'
            : 'thujia-probe-singbox-$listenPort-$attempt.json',
        cleaned,
      );
      Process? proc;
      try {
        proc = await Process.start(
          exe.path,
          ['run', '-c', cfg],
          workingDirectory: exe.parent.path,
          environment: xray ? _xrayGeodataEnv() : null,
        );
        _probeProcs.add(proc);
        await _adopt(proc);
        final ready = await _waitProbePort(proc, listenPort, readyTimeout);
        if (!ready) continue;
        final result = await probeThroughLocalHttp(
          url: url,
          listenPort: listenPort,
          measureLatency: measureLatency,
          measureSpeed: measureSpeed,
          timeout: httpTimeout,
        );
        if (measureLatency && result.latencyMs == null) continue;
        return result;
      } catch (_) {
        continue;
      } finally {
        if (proc != null) {
          _probeProcs.remove(proc);
          try {
            proc.kill();
          } catch (_) {}
        }
      }
    }
    return const ThroughProbeResult();
  }

  @override
  Future<List<ThroughProbeResult>> urlTestThroughBatch({
    required String coreId,
    required String configJson,
    required String url,
    required List<int> listenPorts,
    bool measureSpeed = false,
    bool measureLatency = true,
  }) async {
    if (listenPorts.isEmpty) return const [];
    final empty = [for (final _ in listenPorts) const ThroughProbeResult()];
    final xray = coreId == 'xray';
    final exe = xray ? _xray : _singBox;
    if (!exe.existsSync()) return empty;
    for (final port in listenPorts) {
      if (await _isLocalPortOpen(port)) return empty;
    }
    final cleaned = xray
        ? configJson
        : SingboxConfigBuilder.stripClientKeys(configJson);
    final cfg = await _writeTemp(
      xray
          ? 'thujia-probe-xray-batch-${listenPorts.first}.json'
          : 'thujia-probe-singbox-batch-${listenPorts.first}.json',
      cleaned,
    );
    Process? proc;
    try {
      proc = await Process.start(
        exe.path,
        ['run', '-c', cfg],
        workingDirectory: exe.parent.path,
        environment: xray ? _xrayGeodataEnv() : null,
      );
      _probeProcs.add(proc);
      await _adopt(proc);
      final readyTimeout = Platform.isWindows
          ? const Duration(milliseconds: 5000)
          : const Duration(milliseconds: 2500);
      final firstOk = await _waitProbePort(
        proc,
        listenPorts.first,
        readyTimeout,
      );
      if (!firstOk) return empty;
      if (listenPorts.length > 1) {
        await _waitLocalPorts(
          listenPorts.sublist(1),
          timeout: const Duration(milliseconds: 2000),
        );
      }
      final results = List<ThroughProbeResult>.from(empty);
      Future<List<int>> missIndexes() => Future.value([
        for (var i = 0; i < results.length; i++)
          if (measureLatency
              ? results[i].latencyMs == null
              : results[i].mbps == null)
            i,
      ]);
      await _probePortsLimited(
        listenPorts: listenPorts,
        into: results,
        url: url,
        measureLatency: measureLatency,
        measureSpeed: measureSpeed,
      );
      // Extra waves for failures — same process; living nodes must not stay null.
      for (var wave = 0; wave < 1; wave++) {
        final miss = await missIndexes();
        if (miss.isEmpty) break;
        await Future<void>.delayed(Duration(milliseconds: 200 + wave * 150));
        await _probePortsLimited(
          listenPorts: [for (final i in miss) listenPorts[i]],
          into: results,
          url: url,
          measureLatency: measureLatency,
          measureSpeed: measureSpeed,
          resultIndexes: miss,
        );
      }
      return results;
    } catch (_) {
      return empty;
    } finally {
      if (proc != null) {
        _probeProcs.remove(proc);
        try {
          proc.kill();
        } catch (_) {}
      }
    }
  }

  Future<void> _probePortsLimited({
    required List<int> listenPorts,
    required List<ThroughProbeResult> into,
    required String url,
    required bool measureLatency,
    required bool measureSpeed,
    List<int>? resultIndexes,
  }) async {
    final conc = kThroughBatchHttpConcurrency.clamp(1, listenPorts.length);
    var next = 0;
    Future<void> worker() async {
      while (true) {
        final slot = next++;
        if (slot >= listenPorts.length) return;
        final port = listenPorts[slot];
        final dest = resultIndexes == null ? slot : resultIndexes[slot];
        into[dest] = await probeThroughLocalHttp(
          url: url,
          listenPort: port,
          measureLatency: measureLatency,
          measureSpeed: measureSpeed,
          timeout: kThroughBatchHttpTimeout,
        );
      }
    }

    await Future.wait([for (var i = 0; i < conc; i++) worker()]);
  }

  Future<void> _waitLocalPorts(
    List<int> ports, {
    required Duration timeout,
  }) async {
    if (ports.isEmpty) return;
    await Future.wait([
      for (final port in ports) _waitLocalPort(port, timeout: timeout),
    ]);
  }

  @override
  Future<ThroughProbeResult> urlTestThroughSocks({
    required String coreId,
    required String configText,
    required String url,
    required int socksPort,
    bool measureLatency = true,
    bool measureSpeed = false,
    bool useLiveSocks = false,
  }) async {
    if (!measureLatency && !measureSpeed) return const ThroughProbeResult();
    Process? proc;
    try {
      if (useLiveSocks) {
        final up = await _waitLocalPort(
          socksPort,
          timeout: Platform.isWindows
              ? const Duration(milliseconds: 800)
              : const Duration(milliseconds: 400),
        );
        if (!up) return const ThroughProbeResult();
      } else {
        proc = await _spawnSocksProbe(coreId, configText, socksPort);
        if (proc == null) return const ThroughProbeResult();
      }
      final probeUrl = url.trim().isEmpty
          ? kThroughLatencyUrl
          : socksFriendlyThroughUrl(url);
      int? ms;
      if (measureLatency) {
        ms = await socks5HttpLatencyMs(
          proxyHost: '127.0.0.1',
          proxyPort: socksPort,
          url: probeUrl,
          timeout: Platform.isWindows
              ? const Duration(seconds: 6)
              : const Duration(seconds: 4),
        );
        ms = sanitizeThroughPingMs(ms);
        if (ms == null && measureLatency && !measureSpeed) {
          return const ThroughProbeResult();
        }
      }
      double? mbps;
      if (measureSpeed && (!measureLatency || ms != null)) {
        mbps = await socks5HttpDownloadMbps(
          proxyHost: '127.0.0.1',
          proxyPort: socksPort,
        );
      }
      return ThroughProbeResult(latencyMs: ms, mbps: mbps);
    } catch (_) {
      return const ThroughProbeResult();
    } finally {
      if (proc != null) {
        _probeProcs.remove(proc);
        try {
          proc.kill();
        } catch (_) {}
      }
    }
  }

  Future<Process?> _spawnSocksProbe(
    String coreId,
    String configText,
    int socksPort,
  ) async {
    if (await _isLocalPortOpen(socksPort)) return null;
    switch (coreId) {
      case 'mieru':
        if (!_mieru.existsSync()) return null;
        final home = await _ensureSidecarHome('thujia-mieru-probe');
        final cfg = await _writeTemp(
          'mieru_probe.json',
          SingboxConfigBuilder.stripClientKeys(configText),
        );
        final proc = await Process.start(
          _mieru.path,
          const ['run'],
          workingDirectory: home.path,
          environment: {'MIERU_CONFIG_JSON_FILE': cfg, 'HOME': home.path},
        );
        _probeProcs.add(proc);
        await _adopt(proc);
        final ok = await _waitProbePort(
          proc,
          socksPort,
          _socksProbeWait(coreId),
        );
        if (!ok) {
          _probeProcs.remove(proc);
          try {
            proc.kill();
          } catch (_) {}
          return null;
        }
        return proc;
      case 'trusttunnel':
        if (!_trusttunnel.existsSync()) return null;
        final cfg = await _writeTemp('thujia-probe-tt.toml', configText);
        final proc = await Process.start(_trusttunnel.path, [
          '--config',
          cfg,
        ], workingDirectory: _trusttunnel.parent.path);
        _probeProcs.add(proc);
        await _adopt(proc);
        final ok = await _waitProbePort(
          proc,
          socksPort,
          _socksProbeWait(coreId),
        );
        if (!ok) {
          _probeProcs.remove(proc);
          try {
            proc.kill();
          } catch (_) {}
          return null;
        }
        return proc;
      case 'qwdtt':
        if (!_qwdtt.existsSync()) return null;
        final decoded = jsonDecode(configText);
        if (decoded is! Map) return null;
        final map = Map<String, dynamic>.from(decoded);
        final peer = '${map['peer'] ?? ''}'.trim();
        final hashes = '${map['hashes'] ?? ''}'.trim();
        final password = '${map['password'] ?? ''}'.trim();
        final workers = map['workers'] is int
            ? map['workers'] as int
            : int.tryParse('${map['workers'] ?? ''}') ?? 16;
        if (peer.isEmpty || hashes.isEmpty || password.isEmpty) return null;
        final udp = map['udp_listen_port'] is int
            ? map['udp_listen_port'] as int
            : int.tryParse('${map['udp_listen_port'] ?? ''}') ??
                  QwdttConfigBuilder.udpPortForSocks(socksPort);
        final home = await _ensureSidecarHome('thujia-qwdtt-probe');
        final proc = await Process.start(
          _qwdtt.path,
          QwdttConfigBuilder.cliArgs(
            peer: peer,
            hashes: hashes,
            password: password,
            workers: workers,
            socksListenPort: socksPort,
            udpListenPort: udp,
          ),
          workingDirectory: home.path,
          environment: {'HOME': home.path},
        );
        _probeProcs.add(proc);
        await _adopt(proc);
        final ok = await _waitProbePort(
          proc,
          socksPort,
          _socksProbeWait('qwdtt'),
        );
        if (!ok) {
          _probeProcs.remove(proc);
          try {
            proc.kill();
          } catch (_) {}
          return null;
        }
        return proc;
      case 'csqtt':
        if (!_csqtt.existsSync()) return null;
        final csqttDecoded = jsonDecode(configText);
        if (csqttDecoded is! Map) return null;
        final csqttMap = Map<String, dynamic>.from(csqttDecoded);
        final csqttPeer = '${csqttMap['peer'] ?? ''}'.trim();
        final csqttHashes = '${csqttMap['hashes'] ?? ''}'.trim();
        final csqttPassword = '${csqttMap['password'] ?? ''}'.trim();
        final csqttWorkers = csqttMap['workers'] is int
            ? csqttMap['workers'] as int
            : int.tryParse('${csqttMap['workers'] ?? ''}') ?? 18;
        if (csqttPeer.isEmpty || csqttHashes.isEmpty || csqttPassword.isEmpty) {
          return null;
        }
        final csqttUdp = csqttMap['udp_listen_port'] is int
            ? csqttMap['udp_listen_port'] as int
            : int.tryParse('${csqttMap['udp_listen_port'] ?? ''}') ??
                  CsqttConfigBuilder.udpPortForSocks(socksPort);
        final csqttHome = await _ensureSidecarHome('thujia-csqtt-probe');
        final csqttProc = await Process.start(
          _csqtt.path,
          CsqttConfigBuilder.cliArgs(
            peer: csqttPeer,
            hashes: csqttHashes,
            password: csqttPassword,
            workers: csqttWorkers,
            socksListenPort: socksPort,
            udpListenPort: csqttUdp,
          ),
          workingDirectory: csqttHome.path,
          environment: {'HOME': csqttHome.path},
        );
        _probeProcs.add(csqttProc);
        await _adopt(csqttProc);
        final csqttOk = await _waitProbePort(
          csqttProc,
          socksPort,
          _socksProbeWait('csqtt'),
        );
        if (!csqttOk) {
          _probeProcs.remove(csqttProc);
          try {
            csqttProc.kill();
          } catch (_) {}
          return null;
        }
        return csqttProc;
      case 'openflux':
        if (!_openflux.existsSync()) return null;
        final fluxDecoded = jsonDecode(configText);
        if (fluxDecoded is! Map) return null;
        final fluxMap = Map<String, dynamic>.from(fluxDecoded);
        final fluxSecret = '${fluxMap['secret'] ?? ''}'.trim();
        if (fluxSecret.length < 16) return null;
        final fluxContext = '${fluxMap['context'] ?? 'http://openflux'}'.trim();
        final fluxCodec = '${fluxMap['codec'] ?? 'batched'}'.trim();
        final fluxHome = await _ensureSidecarHome(
          'thujia-openflux-probe-$socksPort',
        );
        final fluxSecretPath = await _writeTemp(
          'openflux-probe-secret.txt',
          fluxSecret,
        );
        final fluxConf = await _writeTemp(
          'thujia-probe-openflux-$socksPort.conf',
          OpenfluxConfigBuilder.renderConf(
            configJson: configText,
            secretPath: fluxSecretPath,
            socksListenPort: socksPort,
          ),
        );
        final fluxProc = await Process.start(
          _openflux.path,
          OpenfluxConfigBuilder.cliArgs(
            confPath: fluxConf,
            secretPath: fluxSecretPath,
            context: fluxContext,
            socksListenPort: socksPort,
            codec: fluxCodec,
          ),
          workingDirectory: fluxHome.path,
          environment: {'HOME': fluxHome.path},
        );
        _probeProcs.add(fluxProc);
        await _adopt(fluxProc);
        final fluxOk = await _waitProbePort(
          fluxProc,
          socksPort,
          _socksProbeWait('openflux'),
        );
        if (!fluxOk) {
          _probeProcs.remove(fluxProc);
          try {
            fluxProc.kill();
          } catch (_) {}
          return null;
        }
        return fluxProc;
      case 'olcrtc':
        if (!_olcrtc.existsSync()) return null;
        final yaml = OlcrtcConfigBuilder.toCliYaml(configText);
        final cfg = await _writeTemp('thujia-probe-olcrtc.yaml', yaml);
        final proc = await Process.start(_olcrtc.path, [
          cfg,
        ], workingDirectory: _olcrtc.parent.path);
        _probeProcs.add(proc);
        await _adopt(proc);
        final ok = await _waitProbePort(
          proc,
          socksPort,
          _socksProbeWait('olcrtc'),
        );
        if (!ok) {
          _probeProcs.remove(proc);
          try {
            proc.kill();
          } catch (_) {}
          return null;
        }
        return proc;
      case 'mihomo':
        if (!_mihomo.existsSync()) return null;
        final home = await _ensureSidecarHome('thujia-mihomo-probe');
        await _copyGeodataTo(home);
        final cleaned = MihomoConfigBuilder.stripClientKeysJson(configText);
        final cfg = await _writeTemp('mihomo-probe.yaml', cleaned);
        final proc = await Process.start(_mihomo.path, [
          '-d',
          home.path,
          '-f',
          cfg,
        ], workingDirectory: home.path);
        _probeProcs.add(proc);
        await _adopt(proc);
        final ok = await _waitProbePort(
          proc,
          socksPort,
          _socksProbeWait('mihomo'),
        );
        if (!ok) {
          _probeProcs.remove(proc);
          try {
            proc.kill();
          } catch (_) {}
          return null;
        }
        return proc;
      default:
        return null;
    }
  }

  Duration _socksProbeWait(String coreId) => switch (coreId) {
    'mieru' => const Duration(seconds: 8),
    'trusttunnel' => const Duration(seconds: 8),
    'mihomo' => const Duration(seconds: 8),
    'qwdtt' => const Duration(seconds: 8),
    'csqtt' => const Duration(seconds: 8),
    'openflux' => const Duration(seconds: 12),
    'olcrtc' => const Duration(seconds: 12),
    _ => const Duration(seconds: 8),
  };

  Future<ThroughProbeResult> _urlTestAwgNative({
    required String configJson,
    required String url,
    required bool measureLatency,
    required bool measureSpeed,
  }) async {
    if (!_awg.existsSync()) return const ThroughProbeResult();
    if (_process != null || _sidecar != null) {
      return const ThroughProbeResult();
    }
    Object? decoded;
    try {
      decoded = jsonDecode(configJson);
    } catch (_) {
      decoded = configJson;
    }
    var conf = decoded is Map
        ? '${decoded['awg_conf'] ?? ''}'.trim()
        : configJson.trim();
    if (!conf.contains('[Interface]')) return const ThroughProbeResult();
    conf = AwgConfigBuilder.prepareNativeConf(conf);
    final cidrs = await _probeDestinationCidrs(url);
    if (cidrs.isEmpty) return const ThroughProbeResult();
    conf = AwgConfigBuilder.restrictAllowedIps(conf, cidrs);
    final path = await _writeTemp('thujia-probe-awg.conf', conf);
    Process? proc;
    var alive = true;
    try {
      proc = await Process.start(_awg.path, [
        '-c',
        path,
      ], workingDirectory: _awg.parent.path);
      _probeProcs.add(proc);
      await _adopt(proc);
      final exited = proc.exitCode.then((_) {
        alive = false;
      });
      await Future.any([
        Future<void>.delayed(const Duration(seconds: 12)),
        exited,
      ]);
      if (!alive) return const ThroughProbeResult();
      return await probeThroughDirectHttp(
        url: url,
        measureLatency: measureLatency,
        measureSpeed: measureSpeed,
        timeout: const Duration(seconds: 8),
      );
    } catch (_) {
      return const ThroughProbeResult();
    } finally {
      if (proc != null) {
        _probeProcs.remove(proc);
        try {
          proc.kill();
        } catch (_) {}
      }
    }
  }

  Future<List<String>> _probeDestinationCidrs(String url) async {
    final hosts = <String>{};
    final latencyHost = Uri.tryParse(url)?.host.trim() ?? '';
    if (latencyHost.isNotEmpty) hosts.add(latencyHost);
    final speedHost = Uri.tryParse(SpeedProbe.probeUrl)?.host.trim() ?? '';
    if (speedHost.isNotEmpty) hosts.add(speedHost);
    final cidrs = <String>[];
    for (final host in hosts) {
      try {
        final addrs = await InternetAddress.lookup(
          host,
        ).timeout(const Duration(seconds: 3));
        for (final a in addrs) {
          cidrs.add(
            a.type == InternetAddressType.IPv6
                ? '${a.address}/128'
                : '${a.address}/32',
          );
        }
      } catch (_) {}
    }
    return cidrs;
  }

  Future<bool> _waitLocalPort(
    int port, {
    Duration timeout = const Duration(milliseconds: 800),
  }) async {
    final sw = Stopwatch()..start();
    while (sw.elapsed < timeout) {
      try {
        final s = await Socket.connect(
          '127.0.0.1',
          port,
          timeout: const Duration(milliseconds: 80),
        );
        s.destroy();
        return true;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
    }
    return false;
  }

  Future<bool> _waitProbePort(Process proc, int port, Duration timeout) async {
    var exited = false;
    unawaited(
      proc.exitCode.then((_) {
        exited = true;
      }),
    );
    final sw = Stopwatch()..start();
    while (sw.elapsed < timeout && !exited) {
      if (await _isLocalPortOpen(port)) return !exited;
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    return false;
  }

  @override
  Future<void> appendDiagLog({
    required String message,
    String tag = 'flutter',
    String level = 'I',
  }) async {
    _pushLog(_stamp(level, tag, message));
  }

  /// Desktop cores are plain sidecar executables: present + their own
  /// `*.version.txt`. No declared-vs-bundled drift to report here.
  @override
  Future<List<CoreInfo>> coresInfo() async {
    const engines = <String, String>{
      'sing-box': 'sing-box',
      'xray': 'Xray',
      'mihomo': 'Mihomo',
      'amneziawg-go': 'AmneziaWG',
      'trusttunnel': 'TrustTunnel',
      'olcrtc': 'olcRTC',
      'mieru': 'Mieru',
      'qwdtt': 'qWDTT',
      'csqtt': 'CSQTT',
      'openflux': 'OpenFlux',
    };
    final rows = <CoreInfo>[];
    for (final entry in engines.entries) {
      final exe = _bundled(entry.key);
      final present = exe.existsSync();
      rows.add(
        CoreInfo(
          id: entry.key,
          label: entry.value,
          lib: exe.path,
          present: present,
          declared: '',
          bundled: present ? (_tryReadVersionTxt(exe) ?? '') : '',
        ),
      );
    }
    return rows;
  }

  /// The desktop engine keeps its own in-memory journal for the log pane, so
  /// there is no shared writer to configure.
  @override
  Future<void> setDiagLogSettings({
    required bool enabled,
    required bool verbose,
  }) async {}

  @override
  Future<TrafficSnapshot> trafficSnapshot() async {
    try {
      if (Platform.isWindows) {
        final ffi = _windowsTraffic?.snapshot();
        if (ffi != null) return ffi;
        final r = await Process.run('netsh', const [
          'interface',
          'ipv4',
          'show',
          'subinterfaces',
        ]).timeout(const Duration(milliseconds: 800));
        return TunTrafficParse.fromNetshSubinterfaces('${r.stdout}');
      }
      final proc = File('/proc/net/dev');
      if (await proc.exists()) {
        return TunTrafficParse.fromProcNetDev(await proc.readAsString());
      }
    } catch (_) {}
    return const TrafficSnapshot();
  }
}
