// Author: Sreeraj P
// Created: 2025 September 25
// Description: Provider for managing authenticator accounts

import 'package:flutter/foundation.dart';

import 'package:sreerajp_authenticator/models/account.dart';
import 'package:sreerajp_authenticator/services/database_service.dart';
import 'package:sreerajp_authenticator/services/encryption_service.dart';
import 'package:sreerajp_authenticator/services/otp_service.dart';
import 'package:sreerajp_authenticator/utils/app_logger.dart';

/// Outcome of an [AccountsProvider.importData] call: how many accounts
/// were newly added versus skipped as duplicates.
class ImportResult {
  final int accountsAdded;
  final int accountsSkipped;

  const ImportResult({this.accountsAdded = 0, this.accountsSkipped = 0});
}

class AccountsProvider extends ChangeNotifier {
  List<Account> _accounts = [];
  final DatabaseService _db = DatabaseService.instance;
  final EncryptionService _encryption = EncryptionService();
  bool _isLoading = false;
  bool _loadFailed = false;

  final Set<String> _selectedTags = {};

  // Getters
  List<Account> get accounts => _accounts;
  bool get isLoading => _isLoading;

  /// The last load failed, so an empty list does not mean an empty vault.
  bool get loadFailed => _loadFailed;
  Set<String> get selectedTags => _selectedTags;

  List<String> get allAvailableTags {
    final tagsSet = <String>{};
    for (final account in _accounts) {
      tagsSet.addAll(account.tags);
    }
    final list = tagsSet.toList();
    list.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return list;
  }

  // ====================== TAG METHODS ======================

  void toggleTag(String tag) {
    final existing = _selectedTags.firstWhere(
      (t) => t.toLowerCase() == tag.toLowerCase(),
      orElse: () => '',
    );
    if (existing.isNotEmpty) {
      _selectedTags.remove(existing);
    } else {
      _selectedTags.add(tag);
    }
    notifyListeners();
  }

  void clearSelectedTags() {
    _selectedTags.clear();
    notifyListeners();
  }

  int getAccountCountForTag(String tag) {
    final target = tag.toLowerCase().trim();
    var count = 0;
    for (final account in _accounts) {
      if (account.tags.any((t) => t.toLowerCase().trim() == target)) {
        count++;
      }
    }
    return count;
  }

  Future<void> renameTag(String oldTag, String newTag) async {
    final oldTarget = oldTag.trim();
    final newTarget = newTag.trim();
    if (oldTarget.isEmpty ||
        newTarget.isEmpty ||
        oldTarget.toLowerCase() == newTarget.toLowerCase()) {
      return;
    }

    try {
      for (final account in _accounts) {
        final hasTag = account.tags.any(
          (t) => t.toLowerCase() == oldTarget.toLowerCase(),
        );
        if (hasTag) {
          final updatedTags = <String>[];
          for (final t in account.tags) {
            if (t.toLowerCase() == oldTarget.toLowerCase()) {
              if (!updatedTags.any(
                (existing) => existing.toLowerCase() == newTarget.toLowerCase(),
              )) {
                updatedTags.add(newTarget);
              }
            } else {
              if (!updatedTags.any(
                (existing) => existing.toLowerCase() == t.toLowerCase(),
              )) {
                updatedTags.add(t);
              }
            }
          }
          final updatedAccount = account.copyWith(tags: updatedTags);
          await _db.updateAccount(updatedAccount);
        }
      }

      if (_selectedTags.any(
        (t) => t.toLowerCase() == oldTarget.toLowerCase(),
      )) {
        _selectedTags.removeWhere(
          (t) => t.toLowerCase() == oldTarget.toLowerCase(),
        );
        _selectedTags.add(newTarget);
      }

      await loadAccounts();
    } catch (e) {
      AppLogger.error('Failed to rename tag', e);
      rethrow;
    }
  }

  Future<void> deleteTag(String tag) async {
    final target = tag.trim();
    if (target.isEmpty) return;

    try {
      for (final account in _accounts) {
        final hasTag = account.tags.any(
          (t) => t.toLowerCase() == target.toLowerCase(),
        );
        if (hasTag) {
          final updatedTags = account.tags
              .where((t) => t.toLowerCase() != target.toLowerCase())
              .toList();
          final updatedAccount = account.copyWith(tags: updatedTags);
          await _db.updateAccount(updatedAccount);
        }
      }

      _selectedTags.removeWhere((t) => t.toLowerCase() == target.toLowerCase());
      await loadAccounts();
    } catch (e) {
      AppLogger.error('Failed to delete tag', e);
      rethrow;
    }
  }

  // ====================== ACCOUNT METHODS ======================

  /// Read everything again, after all app data was deleted.
  Future<void> reloadAfterDataDelete() async {
    _selectedTags.clear();
    await loadAccounts();
  }

  Future<void> loadAccounts() async {
    _isLoading = true;
    await Future.microtask(() => notifyListeners());

    try {
      // SQL already orders by sortOrder, then createdAt. Do not sort again
      // here: Dart's sort is not stable, so accounts with the same sortOrder
      // could change places.
      _accounts = await _db.getAllAccounts();

      // Clear cache and pre-decrypt secrets
      OTPService.clearCache();
      await OTPService.preDecryptAllSecrets(_accounts);

      _loadFailed = false;
    } catch (e) {
      AppLogger.error('Failed to load accounts', e);
      _loadFailed = true;
      _accounts = [];
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> addAccount(Account account) async {
    try {
      final encryptedAccount = account.copyWith(
        secret: await _encryption.encrypt(account.secret),
      );

      await _db.createAccount(encryptedAccount);
      await loadAccounts();
    } catch (e) {
      AppLogger.error('Failed to add account', e);
      rethrow;
    }
  }

  Future<void> updateAccount(Account account) async {
    try {
      await _db.updateAccount(account);
      await loadAccounts();
    } catch (e) {
      AppLogger.error('Failed to update account', e);
      rethrow;
    }
  }

  Future<void> deleteAccount(int id) async {
    try {
      await _db.deleteAccount(id);
      _accounts.removeWhere((account) => account.id == id);
      notifyListeners();
    } catch (e) {
      AppLogger.error('Failed to delete account', e);
      rethrow;
    }
  }

  /// Next HOTP code. The new counter is saved before the code is returned, so
  /// a code is never shown twice. If the save fails, no code is returned.
  Future<OTPGenerationResult> nextHotpCode(Account account) async {
    final index = _accounts.indexWhere((a) => a.id == account.id);
    if (index < 0) {
      return const OTPGenerationResult.failure(
        OTPUnexpectedException('Account is no longer in the list'),
      );
    }
    final current = _accounts[index];
    final result = await OTPService.generateHOTPAsync(current);
    if (!result.isSuccess) return result;

    final counter = current.counter ?? 0;
    try {
      final changed = await _db.setHotpCounter(
        current.id!,
        counter,
        counter + 1,
      );
      if (changed != 1) {
        return const OTPGenerationResult.failure(
          OTPUnexpectedException('HOTP counter was not saved'),
        );
      }
    } catch (e) {
      AppLogger.error('Failed to save HOTP counter', e);
      return OTPGenerationResult.failure(
        OTPUnexpectedException('HOTP counter was not saved', e),
      );
    }

    final updatedIndex = _accounts.indexWhere((a) => a.id == account.id);
    if (updatedIndex >= 0) {
      _accounts[updatedIndex] = _accounts[updatedIndex].copyWith(
        counter: counter + 1,
      );
      notifyListeners();
    }
    return result;
  }

  Future<String> encryptSecret(String plainSecret) async {
    return await _encryption.encrypt(plainSecret);
  }

  Future<void> updateAccountDirect(Account account) async {
    try {
      await _db.updateAccount(account);
      await loadAccounts();
    } catch (e) {
      AppLogger.error('Failed to update account directly', e);
      rethrow;
    }
  }

  Future<String> getDecryptedSecret(String encryptedSecret) async {
    return await _encryption.decrypt(encryptedSecret);
  }

  /// Moves an account in the manual order. The list changes at once; the new
  /// order is then saved in one transaction. If saving fails, the saved order
  /// is read back, so the screen never shows an order that was not saved.
  Future<void> reorderAccounts(int oldIndex, int newIndex) async {
    if (newIndex > oldIndex) {
      newIndex -= 1;
    }
    final updated = List<Account>.of(_accounts);
    final item = updated.removeAt(oldIndex);
    updated.insert(newIndex, item);
    _accounts = [
      for (var i = 0; i < updated.length; i++)
        updated[i].copyWith(sortOrder: i),
    ];
    notifyListeners();

    try {
      await _db.updateSortOrders([
        for (final account in _accounts)
          if (account.id != null) account.id!,
      ]);
    } catch (e) {
      AppLogger.error('Failed to save account order', e);
      await loadAccounts();
    }
  }

  // Bulk operations
  Future<void> deleteMultipleAccounts(List<int> ids) async {
    try {
      for (final id in ids) {
        await _db.deleteAccount(id);
      }
      _accounts.removeWhere((account) => ids.contains(account.id));
      notifyListeners();
    } catch (e) {
      AppLogger.error('Failed to delete multiple accounts', e);
      rethrow;
    }
  }

  Future<void> bulkUpdateTags(
    List<int> ids,
    List<String> tags, {
    bool replace = false,
  }) async {
    try {
      for (final id in ids) {
        final index = _accounts.indexWhere((a) => a.id == id);
        if (index != -1) {
          final account = _accounts[index];
          List<String> updatedTags;
          if (replace) {
            updatedTags = List.from(tags);
          } else {
            final currentSet = account.tags.map((t) => t.toLowerCase()).toSet();
            updatedTags = List.from(account.tags);
            for (final tag in tags) {
              if (!currentSet.contains(tag.toLowerCase())) {
                updatedTags.add(tag);
                currentSet.add(tag.toLowerCase());
              }
            }
          }
          final updatedAccount = account.copyWith(tags: updatedTags);
          await _db.updateAccount(updatedAccount);
        }
      }
      await loadAccounts();
    } catch (e) {
      AppLogger.error('Failed to bulk update tags', e);
      rethrow;
    }
  }

  // ====================== BACKUP & RESTORE ======================

  /// Import treats two accounts with the same key as duplicates.
  static String duplicateKey(Account account) =>
      '${account.name.toLowerCase()}|${(account.issuer ?? '').toLowerCase()}|${account.type.toLowerCase()}';

  /// The keys of the accounts already in the app.
  Set<String> get existingDuplicateKeys => _accounts.map(duplicateKey).toSet();

  /// Add the accounts in [data]. All new accounts are saved together: if this
  /// throws, none of them were saved.
  Future<ImportResult> importData(Map<String, dynamic> data) async {
    try {
      final newAccounts = <Account>[];
      var accountsSkipped = 0;

      // Import accounts, skipping duplicates matched on name + issuer + type.
      if (data['accounts'] != null) {
        final existingKeys = existingDuplicateKeys;
        final accounts = data['accounts'] as List;
        for (final item in accounts) {
          final account = item is Account
              ? item
              : Account.fromMap(item as Map<String, dynamic>);
          final key = duplicateKey(account);
          if (!existingKeys.contains(key)) {
            // Encrypt first, outside the transaction, so it stays short.
            final encryptedAccount = Account(
              name: account.name,
              secret: await _encryption.encrypt(account.secret),
              issuer: account.issuer,
              description: account.description,
              type: account.type,
              counter: account.counter,
              digits: account.digits,
              period: account.period,
              algorithm: account.algorithm,
              tags: account.tags,
              createdAt: account.createdAt,
              sortOrder: account.sortOrder,
            );
            newAccounts.add(encryptedAccount);
            existingKeys.add(key);
          } else {
            accountsSkipped++;
            AppLogger.verbose('Skipped a duplicate account during import');
          }
        }
      }

      await _db.createAccounts(newAccounts);
      await loadAccounts();

      return ImportResult(
        accountsAdded: newAccounts.length,
        accountsSkipped: accountsSkipped,
      );
    } catch (e) {
      AppLogger.error('Failed to import account data', e);
      rethrow;
    }
  }
}
