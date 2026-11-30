import 'dart:async';
import 'package:flutter/material.dart';
import '../core/services/notification_service.dart';
import '../core/services/socket_service.dart';
import '../models/alert_model.dart';
import '../repositories/alert_repository.dart';

class AlertProvider with ChangeNotifier {
  final AlertRepository _alertRepository;
  final SocketService? _socketService;

  StreamSubscription? _alertNewSub;
  StreamSubscription? _alertUpdatedSub;

  List<AlertModel> _alerts = [];
  int _unreadCount = 0;
  bool _isLoading = false;
  String? _error;

  AlertProvider(this._alertRepository, [this._socketService]) {
    _initSocketSubscriptions();
  }

  List<AlertModel> get alerts => _alerts;
  int get unreadCount => _unreadCount;
  bool get isLoading => _isLoading;
  String? get error => _error;

  void _initSocketSubscriptions() {
    if (_socketService == null) return;

    // Real-time new alert broadcast from backend
    _alertNewSub = _socketService!.onAlertNew.listen((data) {
      try {
        final alert = AlertModel.fromJson(data);
        final index = _alerts.indexWhere((a) => a.id.isNotEmpty && a.id == alert.id);
        if (index == -1) {
          _alerts.insert(0, alert);
          if (!alert.isRead) {
            _unreadCount++;
          }
          notifyListeners();

          // Trigger local in-app alert notification
          NotificationService().showAlertNotification(
            title: alert.title,
            message: alert.message,
            severity: alert.severity,
          );
        }
      } catch (e) {
        debugPrint('[AlertProvider] Error parsing incoming socket alert: $e');
      }
    });

    // Real-time alert status update (e.g., marked read by another parent device)
    _alertUpdatedSub = _socketService!.onAlertUpdated.listen((data) {
      try {
        final updatedAlert = AlertModel.fromJson(data);
        final index = _alerts.indexWhere((a) => a.id == updatedAlert.id);
        if (index != -1) {
          final wasRead = _alerts[index].isRead;
          _alerts[index] = updatedAlert;
          if (!wasRead && updatedAlert.isRead && _unreadCount > 0) {
            _unreadCount--;
          }
          notifyListeners();
        }
      } catch (e) {
        debugPrint('[AlertProvider] Error updating socket alert: $e');
      }
    });
  }

  Future<void> fetchAlerts({String? childId}) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final data = await _alertRepository.getAlerts(childId: childId);
      _alerts = data['alerts'];
      _unreadCount = data['unreadCount'];
    } catch (e) {
      _error = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> markAsRead(String alertId) async {
    try {
      if (_socketService != null && _socketService!.isConnected) {
        _socketService!.emitAlertRead(alertId);
      }
      await _alertRepository.markAsRead(alertId);
      final index = _alerts.indexWhere((a) => a.id == alertId);
      if (index != -1) {
        _alerts[index] = AlertModel(
          id: _alerts[index].id,
          childId: _alerts[index].childId,
          type: _alerts[index].type,
          title: _alerts[index].title,
          message: _alerts[index].message,
          severity: _alerts[index].severity,
          isRead: true,
          createdAt: _alerts[index].createdAt,
        );
        if (_unreadCount > 0) _unreadCount--;
        notifyListeners();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _alertNewSub?.cancel();
    _alertUpdatedSub?.cancel();
    super.dispose();
  }
}
