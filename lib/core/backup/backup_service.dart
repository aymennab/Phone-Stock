import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../database/app_database.dart';

class BackupService {
  /// Validates an archive entry before using its name to write to disk.
  /// Only the database and the image directory produced by [createBackup]
  /// are accepted; ZIP entries can otherwise escape the app documents folder.
  static String validateArchiveEntryName(String name) {
    if (name == 'phonestock.sqlite') return name;
    if (name.contains('\\') || p.posix.isAbsolute(name)) {
      throw FormatException('Backup contains an unsafe path');
    }
    final segments = name.split('/');
    if (segments.length < 2 ||
        segments.first != 'device_images' ||
        segments.any(
          (segment) => segment.isEmpty || segment == '.' || segment == '..',
        ) ||
        p.posix.normalize(name) != name) {
      throw FormatException('Backup contains an unsafe path');
    }
    return name;
  }

  Future<Directory> _backupDirectory() async {
    final root = await getApplicationDocumentsDirectory();
    final directory = Directory(p.join(root.path, 'backups'));
    await directory.create(recursive: true);
    return directory;
  }

  Future<File> createBackup() async {
    final directory = await getApplicationDocumentsDirectory();
    final database = File(p.join(directory.path, 'phonestock.sqlite'));
    if (!await database.exists())
      throw StateError('Local database does not exist');

    final backupDirectory = await _backupDirectory();
    final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
    final archiveFile = File(
      p.join(backupDirectory.path, 'phonestock-$stamp.zip'),
    );
    final encoder = ZipFileEncoder();
    encoder.create(archiveFile.path);
    encoder.addFile(database, 'phonestock.sqlite');

    final imageDirectory = Directory(p.join(directory.path, 'device_images'));
    if (await imageDirectory.exists()) {
      await for (final entity in imageDirectory.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is File) {
          final relative = p.relative(entity.path, from: directory.path);
          encoder.addFile(entity, relative);
        }
      }
    }
    encoder.close();
    return archiveFile;
  }

  Future<List<File>> listBackups() async {
    final directory = await _backupDirectory();
    final files = await directory
        .list()
        .where((entity) => entity is File && entity.path.endsWith('.zip'))
        .cast<File>()
        .toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  Future<void> restoreBackup(
    File archiveFile, {
    required AppDatabase database,
  }) async {
    if (!await archiveFile.exists()) throw StateError('Backup file not found');
    final bytes = await archiveFile.readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);

    final root = await getApplicationDocumentsDirectory();
    final databaseEntry = archive.findFile('phonestock.sqlite');
    if (databaseEntry == null)
      throw FormatException('Backup does not contain a valid database');

    final databaseBytes = databaseEntry.content as List<int>;
    if (databaseBytes.length < 16 ||
        String.fromCharCodes(databaseBytes.take(16)) !=
            'SQLite format 3\u0000') {
      throw FormatException('Invalid SQLite database in backup');
    }

    // Check every path before writing any archive content. ZIP filenames are
    // untrusted input and must not be allowed to overwrite arbitrary files.
    for (final entry in archive.files.where((entry) => entry.isFile)) {
      validateArchiveEntryName(entry.name);
    }

    final backupDatabase = File(p.join(root.path, 'phonestock.restore.sqlite'));
    final stagedImages = Directory(p.join(root.path, 'device_images.restore'));
    final currentDatabase = File(p.join(root.path, 'phonestock.sqlite'));
    final previousDatabase = File(
      p.join(root.path, 'phonestock.previous.sqlite'),
    );
    final currentImages = Directory(p.join(root.path, 'device_images'));
    final previousImages = Directory(
      p.join(root.path, 'device_images.previous'),
    );
    await backupDatabase.writeAsBytes(databaseBytes, flush: true);

    // Check that SQLite can read the database and its pages, not just that its
    // first 16 bytes look like a SQLite file.
    final validator = AppDatabase(NativeDatabase(backupDatabase));
    try {
      final integrity = await validator
          .customSelect('PRAGMA integrity_check')
          .getSingle();
      if (integrity.data.values.firstOrNull != 'ok') {
        throw FormatException('Backup database failed SQLite integrity check');
      }
      await validator.customSelect('SELECT id FROM devices LIMIT 0').get();
    } finally {
      await validator.close();
    }

    if (await stagedImages.exists()) await stagedImages.delete(recursive: true);
    await stagedImages.create(recursive: true);

    for (final file in archive.files) {
      if (!file.isFile || file.name == 'phonestock.sqlite') continue;
      final relative = p.posix.relative(file.name, from: 'device_images');
      final target = File(
        p.joinAll([stagedImages.path, ...p.posix.split(relative)]),
      );
      await target.parent.create(recursive: true);
      await target.writeAsBytes(file.content as List<int>, flush: true);
    }

    // Drift must release its file handle before the database file is swapped.
    await database.close();
    if (await previousDatabase.exists()) await previousDatabase.delete();
    if (await previousImages.exists())
      await previousImages.delete(recursive: true);
    var movedCurrentDatabase = false;
    var movedCurrentImages = false;
    try {
      if (await currentDatabase.exists()) {
        await currentDatabase.rename(previousDatabase.path);
        movedCurrentDatabase = true;
      }
      if (await currentImages.exists()) {
        await currentImages.rename(previousImages.path);
        movedCurrentImages = true;
      }
      await backupDatabase.rename(currentDatabase.path);
      await stagedImages.rename(currentImages.path);
    } catch (_) {
      if (await currentDatabase.exists()) await currentDatabase.delete();
      if (await currentImages.exists())
        await currentImages.delete(recursive: true);
      if (movedCurrentDatabase && await previousDatabase.exists()) {
        await previousDatabase.rename(currentDatabase.path);
      }
      if (movedCurrentImages && await previousImages.exists()) {
        await previousImages.rename(currentImages.path);
      }
      rethrow;
    }
    // The replacement is committed. Old files are no longer needed; cleanup
    // failure must not roll back or remove the newly restored database.
    if (await previousDatabase.exists()) {
      await previousDatabase.delete().catchError((_) => previousDatabase);
    }
    if (await previousImages.exists()) {
      await previousImages
          .delete(recursive: true)
          .catchError((_) => previousImages);
    }
  }
}
