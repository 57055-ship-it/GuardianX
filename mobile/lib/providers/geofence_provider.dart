import 'dart:async';
import 'package:flutter/material.dart';
import '../core/services/notification_service.dart';
import '../core/services/socket_service.dart';
import '../models/geofence_model.dart';
import '../repositories/geofence_repository.dart';

class GeofenceProvider with ChangeNotifier {
  final GeofenceRepository _geofenceRepository;
  final SocketService? _socketService;

  StreamSubscription? _geofenceAlertSub;

  List<GeofenceModel> _geofences = [];
  bool _isLoading = false;
  String? _error;

  GeofenceProvider(this._geofenceRepository, [this._socketService]) {
    _initSocketSubscriptions();
  }

  List<GeofenceModel> get geofences => _geofences;
  bool get isLoading => _isLoading;
  String? get error => _error;

  void _initSocketSubscriptions() {
    if (_socketService == null) return;

    _geofenceAlertSub = _socketService!.onGeofenceAlert.listen((data) {
      try {
        final type = data['type']?.toString() ?? '';
        final isExit = type == 'geofence:exited';
        final geofenceName = data['geofenceName'] ?? (data['geofence'] is Map ? data['geofence']['name'] : 'Safe Zone');
        final childName = data['childName'] ?? 'Child';

        final title = isExit ? '⚠️ Safe Zone Exited!' : '📍 Safe Zone Entered';
        final message = data['message'] ?? (isExit 
            ? '$childName has departed $geofenceName.' 
            : '$childName has safely entered $geofenceName.');

        NotificationService().showGeofenceNotification(
          title: title,
          message: message,
          isExit: isExit,
        );
      } catch (e) {
        debugPrint('[GeofenceProvider] Error handling geofence socket alert: $e');
      }
    });
  }

  Future<void> fetchGeofences(String childId) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      _geofences = await _geofenceRepository.getGeofences(childId);
    } catch (e) {
      _error = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> createGeofence({
    required String childId,
    required String name,
    required double latitude,
    required double longitude,
    required double radius,
  }) async {
    try {
      final gf = await _geofenceRepository.createGeofence(
        childId: childId,
        name: name,
        latitude: latitude,
        longitude: longitude,
        radius: radius,
      );
      _geofences.add(gf);
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  @override
  void dispose() {
    _geofenceAlertSub?.cancel();
    super.dispose();
  }
}
