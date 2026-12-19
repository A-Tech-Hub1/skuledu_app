import 'dart:io';
import 'package:path/path.dart' as p;
import '../database/local_db.dart';

class BackupService {
  static const List<int> _sqliteHeaderBytes = [
    0x53, 0x51, 0x4C, 0x69, 0x74, 0x65, 0x20, 0x66, // "SQLite f"
    0x6F, 0x72, 0x6D, 0x61, 0x74, 0x20, 0x33, 0x00, // "ormat 3\0"
  ];

  static Future<String> getLiveDatabasePath() {
    return LocalDatabase.instance.getDatabaseFilePath();
  }

  static Future<String> getDefaultBackupDirectory() async {
    try {
      String? baseHome;
      if (Platform.isWindows) {
        baseHome = Platform.environment['USERPROFILE'];
      } else if (Platform.isMacOS || Platform.isLinux) {
        baseHome = Platform.environment['HOME'];
      }

      if (baseHome != null && baseHome.trim().isNotEmpty) {
        final docsDir = Directory(p.join(baseHome, 'Documents'));
        if (await docsDir.exists()) {
          return p.join(docsDir.path, 'SkulEdu_Backups');
        }
        return p.join(baseHome, 'SkulEdu_Backups');
      }
    } catch (_) {
      // Fallback below
    }

    final livePath = await getLiveDatabasePath();
    return p.join(p.dirname(livePath), 'SkulEdu_Backups');
  }

  static String _sanitizePathInput(String rawPath) {
    var clean = rawPath.trim();
    if ((clean.startsWith('"') && clean.endsWith('"')) ||
        (clean.startsWith("'") && clean.endsWith("'"))) {
      if (clean.length >= 2) {
        clean = clean.substring(1, clean.length - 1).trim();
      }
    }
    return clean;
  }

  static Future<void> _validateSqliteFile(File file) async {
    final len = await file.length();
    if (len < 100) {
      throw Exception('Selected file is too small or empty to be a valid SkulEdu backup.');
    }

    final raf = await file.open();
    try {
      final header = await raf.read(16);
      if (header.length < 16) {
        throw Exception('Unable to read SQLite file header.');
      }
      for (int i = 0; i < 16; i++) {
        if (header[i] != _sqliteHeaderBytes[i]) {
          throw Exception('Selected file is not a valid SQLite database (.db).');
        }
      }
    } finally {
      await raf.close();
    }
  }

  static Future<void> _deleteSidecarFiles(String livePath) async {
    for (final suffix in const ['-wal', '-shm', '-journal']) {
      final sidecar = File('$livePath$suffix');
      if (await sidecar.exists()) {
        await sidecar.delete();
      }
    }
  }

  /// Exports a flushed local copy of skuledu_offline.db to a target folder
  static Future<String> exportBackup({String? customDirectory}) async {
    await LocalDatabase.instance.database;
    await LocalDatabase.instance.checkpointWal();

    final sourcePath = await getLiveDatabasePath();
    final sourceFile = File(sourcePath);

    if (!await sourceFile.exists()) {
      throw Exception('Local database file not found.');
    }

    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';

    final cleanCustom = customDirectory != null ? _sanitizePathInput(customDirectory) : '';
    final targetPath = cleanCustom.isNotEmpty ? cleanCustom : await getDefaultBackupDirectory();
    final targetDir = Directory(targetPath);

    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }

    final destPath = p.join(targetDir.path, 'SkulEdu_Backup_$stamp.db');
    await sourceFile.copy(destPath);
    return destPath;
  }

  /// Validates and restores skuledu_offline.db from a selected backup file path
  static Future<void> restoreBackup(String backupFilePath) async {
    final cleanPath = _sanitizePathInput(backupFilePath);
    if (cleanPath.isEmpty) {
      throw Exception('Please enter or select a backup file path.');
    }

    final backupFile = File(cleanPath);
    if (!await backupFile.exists()) {
      throw Exception('Selected backup file does not exist.');
    }

    await _validateSqliteFile(backupFile);

    final livePath = await getLiveDatabasePath();
    if (p.normalize(backupFile.absolute.path) == p.normalize(File(livePath).absolute.path)) {
      throw Exception('Selected file is already the active live database.');
    }

    await LocalDatabase.instance.closeAndReset();

    final liveFile = File(livePath);
    final rollbackFile = File('$livePath.pre_restore.bak');
    bool hasRollback = false;

    try {
      if (await liveFile.exists()) {
        await liveFile.copy(rollbackFile.path);
        hasRollback = true;
      }

      await _deleteSidecarFiles(livePath);
      await backupFile.copy(livePath);

      // Re-open immediately to verify integrity and apply any pending schema migrations
      await LocalDatabase.instance.database;

      if (hasRollback && await rollbackFile.exists()) {
        await rollbackFile.delete();
      }
    } catch (e) {
      await LocalDatabase.instance.closeAndReset();
      if (hasRollback && await rollbackFile.exists()) {
        await _deleteSidecarFiles(livePath);
        await rollbackFile.copy(livePath);
        await rollbackFile.delete();
        await LocalDatabase.instance.database;
      }
      rethrow;
    }
  }
}