import 'dart:async';
import 'package:flutter/material.dart';
import '../core/services/notification_service.dart';
import '../core/services/socket_service.dart';
import '../repositories/sos_repository.dart';

class SOSProvider with ChangeNotifier {
  final SOSRepository _sosRepository;
  final SocketService? _socketService;

  StreamSubscription? _sosReceivedSub;
  StreamSubscription? _sosAcknowledgedSub;
  StreamSubscription? _sosResolvedSub;

  bool _isTransmitting = false;
  String? _statusMessage;
  String? _error;
  Map<String, dynamic>? _activeSOS;

  SOSProvider(this._sosRepository, [this._socketService]) {
    _initSocketSubscriptions();
  }

  bool get isTransmitting => _isTransmitting;
  String? get statusMessage => _statusMessage;
  String? get error => _error;
  Map<String, dynamic>? get activeSOS => _activeSOS;

  void _initSocketSubscriptions() {
    if (_socketService == null) return;

    _sosReceivedSub = _socketService!.onSOSReceived.listen((data) {
      _activeSOS = data;
      _statusMessage = '🚨 EMERGENCY DISTRESS SIGNAL RECEIVED!';
      notifyListeners();

      try {
        final childName = data['childName']?.toString() ?? 'Child';
        final alert = data['alert'] is Map ? data['alert'] : null;
        final locStr = alert != null && alert['message'] != null
            ? alert['message'].toString()
            : 'Immediate assistance required';
        NotificationService().showSOSNotification(
          childName: childName,
          locationStr: locStr,
        );
      } catch (e) {
        debugPrint('[SOSProvider] Notification trigger error: $e');
      }
    });

    _sosAcknowledgedSub = _socketService!.onSOSAcknowledged.listen((data) {
      _statusMessage = 'SOS has been acknowledged by parent.';
      if (_activeSOS != null) {
        _activeSOS!['status'] = 'acknowledged';
      }
      notifyListeners();
    });

    _sosResolvedSub = _socketService!.onSOSResolved.listen((data) {
      _statusMessage = 'SOS emergency resolved.';
      _activeSOS = null;
      notifyListeners();
    });
  }

  /// Trigger emergency SOS with dual-channel real-time Socket and REST redundancy
  Future<bool> triggerSOS({
    required double latitude,
    required double longitude,
    String? childId,
  }) async {
    _isTransmitting = true;
    _statusMessage = null;
    _error = null;
    notifyListeners();

    try {
      // 1. Try real-time Socket.IO first for sub-100ms dispatch
      if (_socketService != null && _socketService!.isConnected) {
        final socketRes = await _socketService!.emitSOS({
          if (childId != null) 'childId': childId,
          'latitude': latitude,
          'longitude': longitude,
        });

        if (socketRes != null && socketRes['success'] == true) {
          _statusMessage = 'Emergency SOS signal dispatched via real-time network!';
          _activeSOS = socketRes;
          _isTransmitting = false;
          notifyListeners();
          return true;
        }
      }

      // 2. Reliable REST fallback if socket is offline or reconnecting
      final res = await _sosRepository.triggerSOS(
        latitude: latitude,
        longitude: longitude,
        childId: childId,
      );
      _statusMessage = res['message'];
      _isTransmitting = false;
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      _isTransmitting = false;
      notifyListeners();
      return false;
    }
  }

  /// Parent acknowledges active SOS event
  void acknowledgeSOS(String sosId) {
    if (_socketService != null && _socketService!.isConnected) {
      _socketService!.emitSOSAcknowledge(sosId);
    }
  }

  /// Parent marks SOS emergency as resolved
  void resolveSOS(String sosId, {String? resolutionNotes}) {
    if (_socketService != null && _socketService!.isConnected) {
      _socketService!.emitSOSResolve(sosId, resolutionNotes: resolutionNotes);
    }
  }

  @override
  void dispose() {
    _sosReceivedSub?.cancel();
    _sosAcknowledgedSub?.cancel();
    _sosResolvedSub?.cancel();
    super.dispose();
  }
}
