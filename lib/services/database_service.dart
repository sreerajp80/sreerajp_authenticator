// Author: Sreeraj P
// Created: 2025 September 25
// Description: Database service.

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

import 'package:sreerajp_authenticator/models/account.dart';
import 'package:sreerajp_authenticator/utils/constants.dart';

class DatabaseService {
  static Database? _database;
  static final DatabaseService instance = DatabaseService._init();

  DatabaseService._init();

  @visibleForTesting
  static String? testDbPath;

  @visibleForTesting
  static Future<void> resetForTesting() async {
    if (_database != null) {
      await _database!.close();
      _database = null;
    }
  }

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB(AppConstants.databaseName);
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final path = testDbPath ?? join(await getDatabasesPath(), filePath);

    return await openDatabase(
      path,
      version: AppConstants.databaseVersion,
      onCreate: _createDB,
    );
  }

  /// Creates a fresh database schema.
  Future _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE accounts(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        secret TEXT NOT NULL,
        issuer TEXT,
        description TEXT,
        type TEXT NOT NULL,
        counter INTEGER,
        digits INTEGER NOT NULL,
        period INTEGER NOT NULL,
        algorithm TEXT NOT NULL,
        tags TEXT,
        createdAt TEXT NOT NULL,
        sortOrder INTEGER DEFAULT 0
      )
    ''');
  }

  /// Closes the database and removes its file. The next use creates a new,
  /// empty one.
  Future<void> deleteAllData() async {
    final path =
        testDbPath ?? join(await getDatabasesPath(), AppConstants.databaseName);
    await _database?.close();
    _database = null;
    await deleteDatabase(path);
  }

  // ── Account CRUD ──────────────────────────────────────────────────────────

  Future<int> createAccount(Account account) async {
    final db = await database;
    return await db.insert('accounts', account.toMap());
  }

  /// Insert all [accounts] in one transaction: either every row is saved, or
  /// none is.
  Future<void> createAccounts(List<Account> accounts) async {
    if (accounts.isEmpty) return;
    final db = await database;
    await db.transaction((txn) async {
      for (final account in accounts) {
        await txn.insert('accounts', account.toMap());
      }
    });
  }

  Future<List<Account>> getAllAccounts() async {
    final db = await database;
    final result = await db.query('accounts', orderBy: 'sortOrder, createdAt');
    return result.map((json) => Account.fromMap(json)).toList();
  }

  Future<int> updateAccount(Account account) async {
    final db = await database;
    return await db.update(
      'accounts',
      account.toMap(),
      where: 'id = ?',
      whereArgs: [account.id],
    );
  }

  /// Move an HOTP counter from [expected] to [next]. Returns the rows changed:
  /// 0 means the counter had already moved, or this is not an HOTP account.
  Future<int> setHotpCounter(int id, int expected, int next) async {
    final db = await database;
    return await db.rawUpdate(
      "UPDATE accounts SET counter = ? "
      "WHERE id = ? AND COALESCE(counter, 0) = ? AND LOWER(type) = 'hotp'",
      [next, id, expected],
    );
  }

  /// Saves a new manual order: the account with id `ids[i]` gets
  /// `sortOrder = i`. All rows change in one transaction, or none do.
  Future<void> updateSortOrders(List<int> ids) async {
    final db = await database;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (var i = 0; i < ids.length; i++) {
        batch.update(
          'accounts',
          {'sortOrder': i},
          where: 'id = ?',
          whereArgs: [ids[i]],
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<int> deleteAccount(int id) async {
    final db = await database;
    return await db.delete('accounts', where: 'id = ?', whereArgs: [id]);
  }
}
