import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppVersionManifest {
  final String latestVersion;
  final String minSupportedVersion;
  final String windowsUrl;
  final String windowsSha256;
  final String androidUrl;
  final String androidSha256;
  final String releaseNotes;

  const AppVersionManifest({
    required this.latestVersion,
    required this.minSupportedVersion,
    required this.windowsUrl,
    required this.windowsSha256,
    required this.androidUrl,
    required this.androidSha256,
    required this.releaseNotes,
  });

  factory AppVersionManifest.fromJson(Map<String, dynamic> json) {
    return AppVersionManifest(
      latestVersion: (json['latest_version'] ?? '0.0.0').toString().trim(),
      minSupportedVersion:
          (json['min_supported_version'] ?? '0.0.0').toString().trim(),
      windowsUrl: (json['windows_url'] ?? '').toString().trim(),
      windowsSha256: (json['windows_sha256'] ?? '').toString().trim(),
      androidUrl: (json['android_url'] ?? '').toString().trim(),
      androidSha256: (json['android_sha256'] ?? '').toString().trim(),
      releaseNotes: (json['release_notes'] ?? '').toString().trim(),
    );
  }

  String get downloadUrlForCurrentPlatform {
    if (Platform.isWindows) return windowsUrl;
    if (Platform.isAndroid) return androidUrl;
    return '';
  }

  String get expectedSha256ForCurrentPlatform {
    if (Platform.isWindows) return windowsSha256;
    if (Platform.isAndroid) return androidSha256;
    return '';
  }
}

enum UpdateStatus { upToDate, optionalUpdate, mandatoryUpdate, unavailable }

class UpdateCheckResult {
  final UpdateStatus status;
  final String currentVersion;
  final AppVersionManifest? manifest;

  const UpdateCheckResult({
    required this.status,
    required this.currentVersion,
    this.manifest,
  });

  bool get isMandatory => status == UpdateStatus.mandatoryUpdate;
  bool get hasUpdate =>
      status == UpdateStatus.optionalUpdate ||
      status == UpdateStatus.mandatoryUpdate;
}

class ForceUpdateRequiredException implements Exception {
  final String minSupportedVersion;
  final String currentVersion;

  ForceUpdateRequiredException({
    required this.minSupportedVersion,
    required this.currentVersion,
  });

  @override
  String toString() =>
      'App update required before syncing (installed: $currentVersion, minimum: $minSupportedVersion).';
}

class AppUpdaterService {
  static const String manifestUrl = String.fromEnvironment(
    'SKULEDU_VERSION_URL',
    defaultValue:
        'https://github.com/A-Tech-Hub1/skuledu_app/releases/latest/download/version.json',
  );

  static const String _compiledVersion = String.fromEnvironment(
    'SKULEDU_APP_VERSION',
    defaultValue: '',
  );

  static const String _cachedMinVersionKey = 'updater_min_supported_version';
  static const String _cachedManifestJsonKey = 'updater_last_manifest_json';

  static int compareSemVer(String a, String b) {
    List<int> parse(String raw) {
      final clean = raw
          .trim()
          .replaceFirst(RegExp(r'^v', caseSensitive: false), '')
          .split('+')
          .first
          .split('-')
          .first;
      final parts = clean.split('.');
      return List<int>.generate(
        3,
        (i) => i < parts.length ? (int.tryParse(parts[i]) ?? 0) : 0,
      );
    }

    final left = parse(a);
    final right = parse(b);
    for (var i = 0; i < 3; i++) {
      if (left[i] != right[i]) return left[i].compareTo(right[i]);
    }
    return 0;
  }

  static Future<String> getInstalledVersion() async {
    final compiled = _compiledVersion.trim();
    if (compiled.isNotEmpty) return compiled;
    final info = await PackageInfo.fromPlatform();
    return info.version;
  }

  /// Call right BEFORE pushing/pulling data in syncAll().
  /// Throws [ForceUpdateRequiredException] if the local binary is too old.
  static Future<void> assertSyncVersionAllowed() async {
    final prefs = await SharedPreferences.getInstance();
    final minSupported = (prefs.getString(_cachedMinVersionKey) ?? '').trim();
    if (minSupported.isEmpty) return;

    final current = await getInstalledVersion();
    if (compareSemVer(current, minSupported) < 0) {
      throw ForceUpdateRequiredException(
        minSupportedVersion: minSupported,
        currentVersion: current,
      );
    }
  }

  /// Persist minimum supported version returned by HTTP 426 or sync payload.
  static Future<void> saveServerMinSupportedVersion(String minVersion) async {
    final trimmed = minVersion.trim();
    if (trimmed.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cachedMinVersionKey, trimmed);
  }

  /// Non-blocking check safe to call during background sync. Never throws offline.
  static Future<UpdateCheckResult> checkForUpdates({
    String? overrideManifestUrl,
  }) async {
    final currentVersion = await getInstalledVersion();
    final prefs = await SharedPreferences.getInstance();

    try {
      final url = (overrideManifestUrl ?? manifestUrl).trim();
      final response = await http
          .get(
            Uri.parse(url),
            headers: const {
              'Accept': 'application/json',
              'Cache-Control': 'no-cache',
            },
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode != 200) {
        return _evaluateCached(prefs, currentVersion);
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return _evaluateCached(prefs, currentVersion);
      }

      final manifest = AppVersionManifest.fromJson(decoded);
      await prefs.setString(_cachedManifestJsonKey, jsonEncode(decoded));
      await prefs.setString(
        _cachedMinVersionKey,
        manifest.minSupportedVersion,
      );

      return _classify(currentVersion, manifest);
    } catch (_) {
      return _evaluateCached(prefs, currentVersion);
    }
  }

  /// Convenience one-liner for MainShell startup.
  static Future<void> checkAndPrompt(BuildContext context) async {
    final result = await checkForUpdates();
    if (result.hasUpdate && context.mounted) {
      await showUpdateDialog(context, result);
    }
  }

  static UpdateCheckResult _evaluateCached(
    SharedPreferences prefs,
    String currentVersion,
  ) {
    final raw = prefs.getString(_cachedManifestJsonKey);
    if (raw == null || raw.isEmpty) {
      return UpdateCheckResult(
        status: UpdateStatus.unavailable,
        currentVersion: currentVersion,
      );
    }
    try {
      final manifest = AppVersionManifest.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
      return _classify(currentVersion, manifest);
    } catch (_) {
      return UpdateCheckResult(
        status: UpdateStatus.unavailable,
        currentVersion: currentVersion,
      );
    }
  }

  static UpdateCheckResult _classify(
    String currentVersion,
    AppVersionManifest manifest,
  ) {
    if (compareSemVer(currentVersion, manifest.minSupportedVersion) < 0) {
      return UpdateCheckResult(
        status: UpdateStatus.mandatoryUpdate,
        currentVersion: currentVersion,
        manifest: manifest,
      );
    }
    if (compareSemVer(currentVersion, manifest.latestVersion) < 0) {
      return UpdateCheckResult(
        status: UpdateStatus.optionalUpdate,
        currentVersion: currentVersion,
        manifest: manifest,
      );
    }
    return UpdateCheckResult(
      status: UpdateStatus.upToDate,
      currentVersion: currentVersion,
      manifest: manifest,
    );
  }

  /// Downloads binary, verifies SHA-256 checksum, and installs cleanly per OS.
  static Future<void> downloadAndInstall(
    AppVersionManifest manifest, {
    required void Function(double progress, String label) onProgress,
  }) async {
    final downloadUrl = manifest.downloadUrlForCurrentPlatform;
    if (downloadUrl.isEmpty) {
      throw Exception('No installer available for this platform.');
    }

    onProgress(0.0, 'Connecting to update server...');
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(downloadUrl));
      final streamed = await client.send(request).timeout(
            const Duration(minutes: 5),
          );
      if (streamed.statusCode != 200) {
        throw Exception('Download failed (HTTP ${streamed.statusCode}).');
      }

      final tempDir = await getTemporaryDirectory();
      final extension = Platform.isAndroid
          ? '.apk'
          : (downloadUrl.toLowerCase().endsWith('.exe') ? '.exe' : '.zip');
      final targetFile = File(
        p.join(
          tempDir.path,
          'skuledu_update_${manifest.latestVersion}$extension',
        ),
      );

      final sink = targetFile.openWrite();
      final totalBytes = streamed.contentLength ?? 0;
      var receivedBytes = 0;

      await for (final chunk in streamed.stream) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        if (totalBytes > 0) {
          onProgress(
            receivedBytes / totalBytes,
            'Downloading ${(receivedBytes / 1048576).toStringAsFixed(1)} / ${(totalBytes / 1048576).toStringAsFixed(1)} MB',
          );
        } else {
          onProgress(
            0.5,
            'Downloading ${(receivedBytes / 1048576).toStringAsFixed(1)} MB',
          );
        }
      }
      await sink.flush();
      await sink.close();

      // Verify SHA-256 checksum when present
      final expectedHash =
          manifest.expectedSha256ForCurrentPlatform.toLowerCase();
      if (expectedHash.isNotEmpty) {
        onProgress(1.0, 'Verifying package integrity...');
        final digest = await sha256.bind(targetFile.openRead()).first;
        if (digest.toString().toLowerCase() != expectedHash) {
          await targetFile.delete();
          throw Exception(
            'Update file failed integrity verification. Please retry.',
          );
        }
      }

      onProgress(1.0, 'Launching installer...');
      if (Platform.isAndroid) {
        final result = await OpenFilex.open(
          targetFile.path,
          type: 'application/vnd.android.package-archive',
        );
        if (result.type != ResultType.done) {
          throw Exception('Could not open APK installer: ${result.message}');
        }
      } else if (Platform.isWindows) {
        await _launchWindowsUpdate(targetFile);
      }
    } finally {
      client.close();
    }
  }

  static bool _isDirectoryWritable(String dirPath) {
    try {
      final probe = File(
        p.join(dirPath, '.skuledu_write_probe_$pid'),
      );
      probe.writeAsStringSync('ok', flush: true);
      probe.deleteSync();
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _launchWindowsUpdate(File packageFile) async {
    if (packageFile.path.toLowerCase().endsWith('.exe')) {
      await Process.start(
        packageFile.path,
        const [],
        mode: ProcessStartMode.detached,
      );
      exit(0);
    }

    // Bulletproof ZIP in-place update using robocopy with retry, logging,
    // elevation fallback, and visible error reporting.
    final currentExe = Platform.resolvedExecutable;
    final installDir = p.dirname(currentExe);
    final tempDir = p.dirname(packageFile.path);
    final stagingDir = p.join(tempDir, 'skuledu_staging');
    final logFile = p.join(tempDir, 'skuledu_update.log');
    final scriptFile = File(p.join(tempDir, 'apply_skuledu_update.ps1'));
    final needsElevation = !_isDirectoryWritable(installDir);

    String esc(String s) => s.replaceAll("'", "''");
    final script = '''
\$ErrorActionPreference = 'Stop'
\$log = '${esc(logFile)}'
function Log(\$msg) {
  Add-Content -Path \$log -Value ("[" + (Get-Date -Format 's') + "] " + \$msg)
}
try {
  Log "Starting update. Target: ${esc(installDir)}"
  Wait-Process -Id $pid -Timeout 15 -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 2

  if (Test-Path '${esc(stagingDir)}') {
    Remove-Item '${esc(stagingDir)}' -Recurse -Force
  }
  Log "Extracting ${esc(packageFile.path)}"
  Expand-Archive -Path '${esc(packageFile.path)}' -DestinationPath '${esc(stagingDir)}' -Force

  Log "Copying files with robocopy..."
  & robocopy '${esc(stagingDir)}' '${esc(installDir)}' /E /IS /IT /R:15 /W:1 /NP /NFL /NDL | Out-File -FilePath \$log -Append
  \$rc = \$LASTEXITCODE
  Log "robocopy exit code: \$rc"
  if (\$rc -ge 8) {
    throw "Failed to copy updated files (robocopy exit code \$rc)."
  }

  Remove-Item '${esc(stagingDir)}' -Recurse -Force -ErrorAction SilentlyContinue
  Log "Update applied successfully. Relaunching..."
  Start-Process -FilePath '${esc(currentExe)}' -WorkingDirectory '${esc(installDir)}'
} catch {
  Log "UPDATE ERROR: \$_"
  Add-Type -AssemblyName System.Windows.Forms
  [System.Windows.Forms.MessageBox]::Show(
    "SkulEdu update could not finish:`n\$_`n`nLog: \$log",
    "SkulEdu Update Error",
    [System.Windows.Forms.MessageBoxButtons]::OK,
    [System.Windows.Forms.MessageBoxIcon]::Error
  ) | Out-Null
}
''';
    await scriptFile.writeAsString(script, flush: true);

    // Use Start-Process via Process.run so Windows fully detaches the updater
    // outside Flutter's process tree before we exit (prevents silent non-starts).
    final escapedScript = scriptFile.path.replaceAll("'", "''");
    final psVerb = needsElevation ? ' -Verb RunAs' : '';
    final psLaunch =
        "Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden$psVerb "
        "-ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File','\"$escapedScript\"')";
    final launcher = await Process.run(
      'powershell.exe',
      ['-NoProfile', '-NonInteractive', '-Command', psLaunch],
    );
    if (launcher.exitCode != 0) {
      throw Exception('Could not start updater: ${launcher.stderr}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));
    exit(0);
  }

  /// Displays a non-interruptive optional update dialog or non-dismissible forced update gate.
  static Future<void> showUpdateDialog(
    BuildContext context,
    UpdateCheckResult result,
  ) async {
    final manifest = result.manifest;
    if (!result.hasUpdate || manifest == null || !context.mounted) return;

    await showDialog<void>(
      context: context,
      barrierDismissible: !result.isMandatory,
      builder: (_) => _UpdateDialog(result: result),
    );
  }
}

class _UpdateDialog extends StatefulWidget {
  final UpdateCheckResult result;

  const _UpdateDialog({required this.result});

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  bool _downloading = false;
  double _progress = 0;
  String _statusLabel = '';
  String? _error;

  Future<void> _startUpdate() async {
    setState(() {
      _downloading = true;
      _error = null;
      _progress = 0;
      _statusLabel = 'Starting download...';
    });

    try {
      await AppUpdaterService.downloadAndInstall(
        widget.result.manifest!,
        onProgress: (progress, label) {
          if (!mounted) return;
          setState(() {
            _progress = progress.clamp(0.0, 1.0);
            _statusLabel = label;
          });
        },
      );
      if (mounted && Platform.isAndroid && !widget.result.isMandatory) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final manifest = widget.result.manifest!;
    final isMandatory = widget.result.isMandatory;

    return PopScope(
      canPop: !isMandatory && !_downloading,
      child: AlertDialog(
        title: Text(
          isMandatory
              ? 'Required Update (v${manifest.latestVersion})'
              : 'Update Available (v${manifest.latestVersion})',
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Installed: v${widget.result.currentVersion}  →  New: v${manifest.latestVersion}',
                style: Theme.of(context)
                    .textTheme
                    .labelMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                isMandatory
                    ? 'Your version (${widget.result.currentVersion}) must be updated before syncing so your school data stays protected.'
                    : 'A newer version of SkulEdu is ready. You can keep working offline and update whenever convenient.',
              ),
              if (manifest.releaseNotes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  manifest.releaseNotes,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              if (_downloading) ...[
                const SizedBox(height: 16),
                LinearProgressIndicator(value: _progress),
                const SizedBox(height: 6),
                Text(_statusLabel, style: Theme.of(context).textTheme.bodySmall),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (!isMandatory && !_downloading)
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Later'),
            ),
          FilledButton(
            onPressed: _downloading ? null : _startUpdate,
            child: Text(_downloading ? 'Updating...' : 'Update Now'),
          ),
        ],
      ),
    );
  }
}