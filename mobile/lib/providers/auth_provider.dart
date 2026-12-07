import 'dart:async';
import 'package:flutter/material.dart';
import '../core/services/app_blocker_service.dart';
import '../core/services/storage_service.dart';
import '../core/services/biometric_service.dart';
import '../core/services/socket_service.dart';
import '../models/user_model.dart';
import '../repositories/auth_repository.dart';

enum AuthStatus { uninitialized, authenticated, unauthenticated, loading }

class AuthProvider with ChangeNotifier {
  final AuthRepository _authRepository;
  final StorageService _storageService;
  final BiometricService _biometricService;
  final SocketService? _socketService;
  final AppBlockerNativeService _blockerNativeService = AppBlockerNativeService();

  AuthStatus _status = AuthStatus.uninitialized;
  UserModel? _currentUser;
  String? _errorMessage;
  String? _pendingApprovalCode;
  String? _signOutApprovalMessage;
  StreamSubscription<Map<String, dynamic>>? _signOutApprovedSub;
  StreamSubscription<Map<String, dynamic>>? _signOutDeniedSub;

  AuthProvider(
    this._authRepository,
    this._storageService,
    this._biometricService, [
    this._socketService,
  ]) {
    _listenToSignOutEvents();
    checkSession();
  }

  AuthStatus get status => _status;
  UserModel? get currentUser => _currentUser;
  String? get errorMessage => _errorMessage;
  String? get pendingApprovalCode => _pendingApprovalCode;
  String? get signOutApprovalMessage => _signOutApprovalMessage;
  bool get isAuthenticated => _status == AuthStatus.authenticated;
  BiometricService get biometricService => _biometricService;

  void _listenToSignOutEvents() {
    _signOutApprovedSub?.cancel();
    _signOutDeniedSub?.cancel();

    _signOutApprovedSub = _socketService?.onChildSignOutApproved.listen((data) {
      if (!isChild) return;
      _pendingApprovalCode = data['approvalCode']?.toString();
      _signOutApprovalMessage =
          data['message']?.toString() ?? 'Parent approved signing out.';
      notifyListeners();
    });

    _signOutDeniedSub = _socketService?.onChildSignOutDenied.listen((data) {
      if (!isChild) return;
      _pendingApprovalCode = null;
      _signOutApprovalMessage =
          data['message']?.toString() ?? 'Parent denied your sign-out request.';
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _signOutApprovedSub?.cancel();
    _signOutDeniedSub?.cancel();
    super.dispose();
  }

  String? get role => _currentUser?.role ?? _storageService.role;
  bool get isParent => role == 'parent';
  bool get isChild => role == 'child';
  String? get childId => _storageService.childId ?? _currentUser?.id;

  Future<void> checkSession() async {
    _status = AuthStatus.loading;
    notifyListeners();

    if (_storageService.isAuthenticated) {
      if (_storageService.token != null && _storageService.token!.isNotEmpty) {
        _socketService?.connect(_storageService.token!);
      }
      // Pre-populate user from cached preferences so app launches into dashboard immediately
      if (_storageService.role != null) {
        _currentUser = UserModel(
          id: _storageService.childId ?? _storageService.userId ?? '',
          tenantId: _storageService.tenantId ?? '',
          role: _storageService.role!,
          name: _storageService.userName ?? 'User',
          email: '',
        );
        _status = AuthStatus.authenticated;
        if (_storageService.role == 'child') {
          _blockerNativeService.setChildProtectionActive(true);
        }
        notifyListeners();
      }

      try {
        final profile = await _authRepository.getProfile();
        _currentUser = profile;
        _status = AuthStatus.authenticated;
        if (profile.role == 'child') {
          _blockerNativeService.setChildProtectionActive(true);
          flushPendingTamperEvents();
        }
        notifyListeners();
      } catch (e) {
        // Only invalidate on explicit 401 unauthorized, not network/timeout errors
        final errStr = e.toString().toLowerCase();
        if (errStr.contains('401') || errStr.contains('unauthorized') || errStr.contains('invalid token')) {
          await _storageService.clearAuthData();
          _currentUser = null;
          _status = AuthStatus.unauthenticated;
          notifyListeners();
        }
      }
    } else {
      _status = AuthStatus.unauthenticated;
      notifyListeners();
    }
  }

  Future<bool> login(String email, String password) async {
    _status = AuthStatus.loading;
    _errorMessage = null;
    notifyListeners();

    try {
      final res = await _authRepository.login(email, password);
      final tokens = res['tokens'];
      final userJson = res['user'];

      _currentUser = UserModel.fromJson(userJson);

      await _storageService.saveAuthData(
        accessToken: tokens['accessToken'],
        refreshToken: tokens['refreshToken'],
        role: _currentUser!.role,
        userId: _currentUser!.id,
        userName: _currentUser!.name,
        tenantId: _currentUser!.tenantId,
      );

      if (_currentUser!.role == 'parent') {
        await _biometricService.saveParentCredentials(email, password);
      }

      if (tokens['accessToken'] != null) {
        _socketService?.connect(tokens['accessToken']);
      }

      _status = AuthStatus.authenticated;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      _status = AuthStatus.unauthenticated;
      notifyListeners();
      return false;
    }
  }

  Future<bool> loginWithBiometrics() async {
    _status = AuthStatus.loading;
    _errorMessage = null;
    notifyListeners();

    try {
      final isSupported = await _biometricService.canCheckBiometrics();
      if (!isSupported) {
        _errorMessage = 'Biometric authentication (Face ID / Fingerprint) is not supported on this device.';
        _status = AuthStatus.unauthenticated;
        notifyListeners();
        return false;
      }

      final authenticated = await _biometricService.authenticate(
        reason: 'Please authenticate with Face ID / Fingerprint to log into GuardianX Parent Portal',
      );

      if (!authenticated) {
        _errorMessage = 'Biometric authentication was cancelled or failed.';
        _status = AuthStatus.unauthenticated;
        notifyListeners();
        return false;
      }

      final savedEmail = await _biometricService.getSavedParentEmail();
      final savedPassword = await _biometricService.getSavedParentPassword();

      if (savedEmail != null && savedPassword != null && savedEmail.isNotEmpty && savedPassword.isNotEmpty) {
        return await login(savedEmail, savedPassword);
      } else if (_storageService.isAuthenticated && _storageService.role == 'parent') {
        _currentUser = await _authRepository.getProfile();
        if (_storageService.token != null && _storageService.token!.isNotEmpty) {
          _socketService?.connect(_storageService.token!);
        }
        _status = AuthStatus.authenticated;
        notifyListeners();
        return true;
      } else {
        _errorMessage = 'No saved parent credentials found. Please sign in with email and password once to enable Face ID / Fingerprint.';
        _status = AuthStatus.unauthenticated;
        notifyListeners();
        return false;
      }
    } catch (e) {
      _errorMessage = 'Biometric sign-in error: $e';
      _status = AuthStatus.unauthenticated;
      notifyListeners();
      return false;
    }
  }

  Future<bool> register({
    required String name,
    required String email,
    required String password,
    String? familyName,
  }) async {
    _status = AuthStatus.loading;
    _errorMessage = null;
    notifyListeners();

    try {
      final res = await _authRepository.register(
        name: name,
        email: email,
        password: password,
        familyName: familyName,
      );

      final tokens = res['tokens'];
      final userJson = res['user'];

      _currentUser = UserModel.fromJson(userJson);

      await _storageService.saveAuthData(
        accessToken: tokens['accessToken'],
        refreshToken: tokens['refreshToken'],
        role: _currentUser!.role,
        userId: _currentUser!.id,
        userName: _currentUser!.name,
        tenantId: _currentUser!.tenantId,
      );

      if (_currentUser!.role == 'parent') {
        await _biometricService.saveParentCredentials(email, password);
      }

      if (tokens['accessToken'] != null) {
        _socketService?.connect(tokens['accessToken']);
      }

      _status = AuthStatus.authenticated;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      _status = AuthStatus.unauthenticated;
      notifyListeners();
      return false;
    }
  }

  Future<void> setChildSession({
    required String accessToken,
    required String refreshToken,
    required String childId,
    required String childName,
    required String tenantId,
  }) async {
    await _storageService.saveAuthData(
      accessToken: accessToken,
      refreshToken: refreshToken,
      role: 'child',
      userId: childId,
      userName: childName,
      tenantId: tenantId,
      childId: childId,
    );

    _currentUser = UserModel(
      id: childId,
      tenantId: tenantId,
      role: 'child',
      name: childName,
      email: 'child@guardianx.local',
    );

    _socketService?.connect(accessToken);
    await _blockerNativeService.setChildProtectionActive(true);

    _status = AuthStatus.authenticated;
    notifyListeners();
  }

  /// Child devices cannot sign out without explicit parent authorization.
  Future<bool> logout({bool parentAuthorized = false}) async {
    if (isChild && !parentAuthorized) {
      _errorMessage = 'Parent permission is required to sign out of a child device.';
      notifyListeners();
      return false;
    }

    if (isChild) {
      await _blockerNativeService.stopBlockerService();
    }
    _pendingApprovalCode = null;
    _signOutApprovalMessage = null;
    _socketService?.disconnect();
    await _storageService.clearAuthData();
    _currentUser = null;
    _status = AuthStatus.unauthenticated;
    notifyListeners();
    return true;
  }

  /// Send a real-time sign-out approval request to the parent
  Future<bool> requestChildLogoutApproval() async {
    _errorMessage = null;
    try {
      final res = await _authRepository.requestChildLogout();
      if (res['success'] == true) {
        _signOutApprovalMessage =
            res['message']?.toString() ?? 'Request sent to your parent for approval.';
        notifyListeners();
        return true;
      }
      _errorMessage = res['message']?.toString() ?? 'Failed to request parent approval.';
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  /// Verify parent password OR parent approval code on backend before signing out a child device
  Future<bool> authorizeChildLogout({
    String? parentPassword,
    String? approvalCode,
  }) async {
    _errorMessage = null;
    try {
      final res = await _authRepository.authorizeChildLogout(
        parentPassword: parentPassword,
        approvalCode: approvalCode,
      );
      if (res['success'] == true && res['authorized'] == true) {
        return await logout(parentAuthorized: true);
      }
      _errorMessage = res['message']?.toString() ?? 'Parent authorization failed.';
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  /// Parent approves or denies a child sign-out request and receives a 6-digit approval code
  Future<Map<String, dynamic>?> approveChildLogout(
    String childId, {
    bool approve = true,
  }) async {
    _errorMessage = null;
    try {
      final res = await _authRepository.approveChildLogout(childId, approve: approve);
      return res;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  /// Verify parent password on child device to temporarily unlock Android Settings (5 min)
  Future<bool> verifyParentForMaintenance(String parentPassword) async {
    _errorMessage = null;
    try {
      final res = await _authRepository.verifyParentPassword(parentPassword);
      if (res['success'] == true && res['verified'] == true) {
        final duration = (res['maintenanceDurationSeconds'] as num?)?.toInt() ?? 300;
        await _blockerNativeService.setMaintenanceUnlock(duration);
        return true;
      }
      _errorMessage = res['message']?.toString() ?? 'Invalid parent password.';
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  /// Flush queued native anti-tamper / force-stop attempt events to backend alerts
  Future<void> flushPendingTamperEvents() async {
    if (!isChild || !AppBlockerNativeService.isPlatformSupported) return;
    try {
      final events = await _blockerNativeService.consumePendingTamperEvents();
      for (final evt in events) {
        await _authRepository.reportTamperAttempt(
          reason: evt['reason']?.toString() ?? 'Attempted to modify GuardianX protection',
          targetPackage: evt['targetPackage']?.toString(),
        );
      }
    } catch (e) {
      debugPrint('[AuthProvider] Tamper event upload skipped: $e');
    }
  }
}

