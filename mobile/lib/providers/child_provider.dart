import 'dart:async';
import 'package:flutter/material.dart';
import '../core/services/socket_service.dart';
import '../models/child_profile_model.dart';
import '../models/device_model.dart';
import '../repositories/child_repository.dart';

class ChildProvider with ChangeNotifier {
  final ChildRepository _childRepository;
  final SocketService? _socketService;

  StreamSubscription? _deviceStatusSub;

  List<ChildProfileModel> _children = [];
  ChildProfileModel? _selectedChild;
  bool _isLoading = false;
  String? _error;

  ChildProvider(this._childRepository, [this._socketService]) {
    _initSocketSubscriptions();
  }

  void _initSocketSubscriptions() {
    if (_socketService == null) return;

    _deviceStatusSub = _socketService!.onDeviceStatus.listen((data) {
      try {
        final targetChildId = data['childId']?.toString();
        if (targetChildId == null || targetChildId.isEmpty) return;

        final isOnline = data['isOnline'] as bool?;
        final rawBattery = data['batteryLevel'];
        final batteryLevel = rawBattery is num
            ? rawBattery.toInt()
            : int.tryParse(rawBattery?.toString() ?? '');
        final lastSeen = data['lastSeen'] != null
            ? DateTime.tryParse(data['lastSeen'].toString())
            : DateTime.now();

        bool updated = false;
        _children = _children.map((child) {
          if (child.id == targetChildId || child.userId == targetChildId) {
            updated = true;
            final updatedDevice = (child.device ??
                    DeviceModel(
                      id: '',
                      tenantId: child.tenantId,
                      childId: child.id,
                      deviceName: 'Child Device',
                      platform: 'android',
                      deviceIdentifier: '',
                      batteryLevel: batteryLevel ?? 100,
                      isOnline: isOnline ?? true,
                      lastSeen: lastSeen,
                    ))
                .copyWith(
              isOnline: isOnline,
              batteryLevel: batteryLevel,
              lastSeen: lastSeen,
            );
            final updatedChild = child.copyWith(device: updatedDevice);
            if (_selectedChild?.id == child.id) {
              _selectedChild = updatedChild;
            }
            return updatedChild;
          }
          return child;
        }).toList();

        if (updated) {
          notifyListeners();
        }
      } catch (e) {
        debugPrint('[ChildProvider] Error handling socket device:status: $e');
      }
    });
  }

  List<ChildProfileModel> get children => _children;
  ChildProfileModel? get selectedChild => _selectedChild;
  bool get isLoading => _isLoading;
  String? get error => _error;

  Future<void> fetchChildren() async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      _children = await _childRepository.getChildren();
      if (_children.isNotEmpty && _selectedChild == null) {
        _selectedChild = _children.first;
      }
    } catch (e) {
      _error = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void selectChild(ChildProfileModel child) {
    _selectedChild = child;
    notifyListeners();
  }

  Future<bool> createChild(String name, {DateTime? dateOfBirth}) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final newChild = await _childRepository.createChild(name, dateOfBirth: dateOfBirth);
      _children.add(newChild);
      _selectedChild = newChild;
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  @override
  void dispose() {
    _deviceStatusSub?.cancel();
    super.dispose();
  }
}
