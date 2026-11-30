import 'dart:async';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../core/services/location_service.dart';
import '../core/services/socket_service.dart';
import '../models/location_model.dart';
import '../repositories/location_repository.dart';

class LocationProvider with ChangeNotifier {
  final LocationRepository _locationRepository;
  final LocationService _locationService = LocationService();
  final SocketService? _socketService;

  StreamSubscription? _socketLocationSub;
  StreamSubscription? _socketRequestSub;

  LocationModel? _latestLocation;
  List<LocationModel> _history = [];
  bool _isLoading = false;
  String? _error;

  // Real-time Child Device GPS tracking state
  LocationPermissionState _permissionState = LocationPermissionState.denied;
  StreamSubscription<LocationResult>? _positionSubscription;
  bool _isTrackingActive = false;
  LocationResult? _currentChildPosition;
  int _pendingOfflinePoints = 0;
  DateTime? _lastTransmittedTime;
  LocationResult? _lastTransmittedPosition;

  LocationProvider(this._locationRepository, [this._socketService]) {
    _initSocketSubscriptions();
  }

  LocationModel? get latestLocation => _latestLocation;
  List<LocationModel> get history => _history;
  bool get isLoading => _isLoading;
  String? get error => _error;

  LocationPermissionState get permissionState => _permissionState;
  bool get isTrackingActive => _isTrackingActive;
  LocationResult? get currentChildPosition => _currentChildPosition;
  int get pendingOfflinePoints => _pendingOfflinePoints;

  void _initSocketSubscriptions() {
    if (_socketService == null) return;

    // Parent receives real-time updates of child location
    _socketLocationSub = _socketService!.onLocationUpdated.listen((data) {
      try {
        final loc = LocationModel.fromJson(data);
        _latestLocation = loc;
        final exists = _history.any((h) => h.id.isNotEmpty && h.id == loc.id);
        if (!exists) {
          _history.insert(0, loc);
        }
        notifyListeners();
      } catch (e) {
        debugPrint('[LocationProvider] Error handling socket location:updated: $e');
      }
    });

    // Child device receives immediate location request from parent
    _socketRequestSub = _socketService!.onLocationRequest.listen((data) async {
      debugPrint('[LocationProvider] Child received location:request from parent');
      try {
        final loc = await _locationService.getCurrentLocation();
        if (loc.hasRealSignal) {
          _currentChildPosition = loc;
          notifyListeners();
          await _transmitLocation(loc, childId: data['childId']?.toString());
        }
      } catch (e) {
        debugPrint('[LocationProvider] Error handling socket location:request: $e');
      }
    });
  }

  /// Transmit location via Socket.IO real-time event and persist to REST backend
  Future<void> _transmitLocation(LocationResult pos, {String? childId}) async {
    final payload = {
      if (childId != null) 'childId': childId,
      'latitude': pos.latitude,
      'longitude': pos.longitude,
      'accuracy': pos.accuracy,
      'speed': pos.speed,
      'altitude': pos.altitude,
      'heading': pos.heading,
      'timestamp': DateTime.now().toIso8601String(),
    };

    // Emit through Socket.IO for instant real-time broadcast to parents
    if (_socketService != null && _socketService!.isConnected) {
      _socketService!.emitLocationUpdate(payload);
    }

    // Also persist via REST repository for complete redundancy & offline queueing
    await _locationRepository.recordLocation(
      latitude: pos.latitude,
      longitude: pos.longitude,
      accuracy: pos.accuracy,
      speed: pos.speed,
      altitude: pos.altitude,
      heading: pos.heading,
      childId: childId,
    );
  }

  /// Parent: Request immediate real-time location update from child device
  Future<bool> requestRealtimeLocation(String childId) async {
    if (_socketService != null && _socketService!.isConnected) {
      return await _socketService!.requestLocation(childId: childId);
    }
    await fetchLatestLocation(childId);
    return true;
  }

  /// Parent: Fetch latest location of a child from server
  Future<void> fetchLatestLocation(String childId) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      _latestLocation = await _locationRepository.getLatestLocation(childId);
    } catch (e) {
      _error = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Parent: Fetch location history breadcrumbs of a child
  Future<void> fetchLocationHistory(String childId) async {
    try {
      _history = await _locationRepository.getLocationHistory(childId);
      notifyListeners();
    } catch (e) {
      _error = e.toString();
    }
  }

  /// Child: Initialize and start real GPS sensor stream updates
  Future<void> startChildLocationTracking({String? childId}) async {
    if (_isTrackingActive) return;

    _permissionState = await _locationService.checkPermissions();
    if (_permissionState != LocationPermissionState.granted) {
      _permissionState = await _locationService.requestPermissions();
    }
    notifyListeners();

    if (_permissionState != LocationPermissionState.granted) {
      debugPrint('[LocationProvider] Cannot start tracking: GPS Permission or Service unavailable.');
      return;
    }

    _isTrackingActive = true;
    notifyListeners();

    // Perform immediate real location fix
    try {
      final initialRes = await _locationService.getCurrentLocation();
      if (initialRes.hasRealSignal) {
        _currentChildPosition = initialRes;
        await _transmitLocation(initialRes, childId: childId);
        _lastTransmittedTime = DateTime.now();
        _lastTransmittedPosition = initialRes;
      }
    } catch (e) {
      debugPrint('[LocationProvider] Initial location sync error: $e');
    }

    // Subscribe to sensor stream with 20m distance filter and 30s interval for battery/quota optimization
    _positionSubscription = _locationService
        .getPositionStream(distanceFilterMeters: 20, timeIntervalSeconds: 30)
        .listen(
      (pos) async {
        _currentChildPosition = pos;
        notifyListeners();

        if (pos.hasRealSignal) {
          // Client-side throttle: skip redundant transmits if device is stationary (< 15m) and < 60s elapsed
          final now = DateTime.now();
          if (_lastTransmittedTime != null && _lastTransmittedPosition != null) {
            final elapsedSec = now.difference(_lastTransmittedTime!).inSeconds;
            final distMeters = Geolocator.distanceBetween(
              _lastTransmittedPosition!.latitude,
              _lastTransmittedPosition!.longitude,
              pos.latitude,
              pos.longitude,
            );
            if (distMeters < 15 && elapsedSec < 60) {
              return;
            }
          }

          try {
            await _transmitLocation(pos, childId: childId);
            _lastTransmittedTime = now;
            _lastTransmittedPosition = pos;
            if (_pendingOfflinePoints > 0) _pendingOfflinePoints = 0;
          } catch (e) {
            _pendingOfflinePoints++;
            debugPrint('[LocationProvider] Location sync queued offline point count: $_pendingOfflinePoints');
          }
        }
      },
      onError: (err) {
        debugPrint('[LocationProvider] Position stream error: $err');
      },
    );
  }

  /// Child: Stop active location sensor stream
  void stopChildLocationTracking() {
    _positionSubscription?.cancel();
    _positionSubscription = null;
    _isTrackingActive = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _socketLocationSub?.cancel();
    _socketRequestSub?.cancel();
    _positionSubscription?.cancel();
    super.dispose();
  }
}
