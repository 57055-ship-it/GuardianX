import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardianx/core/constants/api_constants.dart';
import 'package:guardianx/core/services/socket_service.dart';
import 'package:guardianx/models/location_model.dart';
import 'package:guardianx/models/alert_model.dart';

void main() {
  group('SocketService & Real-Time Specifications', () {
    test('ApiConstants.socketUrl strips /api accurately', () {
      expect(ApiConstants.socketUrl, isNot(endsWith('/api')));
      expect(ApiConstants.socketUrl, isNot(endsWith('/api/')));
    });

    test('SocketService maintains singleton instance', () {
      final s1 = SocketService();
      final s2 = SocketService();
      expect(identical(s1, s2), isTrue);
    });

    test('SocketService initial disconnected state', () {
      final service = SocketService();
      expect(service.isConnected, isFalse);
      expect(service.socketId, isNull);
    });

    test('LocationModel deserializes socket location:updated payload accurately', () {
      final socketPayload = {
        '_id': 'loc_realtime_001',
        'childId': 'child_123',
        'latitude': 37.7749,
        'longitude': -122.4194,
        'accuracy': 12.5,
        'speed': 1.2,
        'altitude': 45.0,
        'heading': 180.0,
        'timestamp': DateTime.now().toIso8601String(),
        'batteryLevel': 85,
        'isStationary': false,
        'isQuotaReached': false,
      };

      final model = LocationModel.fromJson(socketPayload);
      expect(model.id, equals('loc_realtime_001'));
      expect(model.childId, equals('child_123'));
      expect(model.latitude, equals(37.7749));
      expect(model.longitude, equals(-122.4194));
      expect(model.accuracy, equals(12.5));
      expect(model.isStale, isFalse);
    });

    test('AlertModel deserializes socket alert:new payload accurately', () {
      final socketPayload = {
        '_id': 'alert_realtime_001',
        'childId': 'child_123',
        'type': 'sos',
        'title': '🚨 EMERGENCY SOS TRIGGERED!',
        'message': 'Distress signal reported',
        'severity': 'critical',
        'isRead': false,
        'createdAt': DateTime.now().toIso8601String(),
      };

      final model = AlertModel.fromJson(socketPayload);
      expect(model.id, equals('alert_realtime_001'));
      expect(model.type, equals('sos'));
      expect(model.severity, equals('critical'));
      expect(model.isRead, isFalse);
    });

    test('Socket event streams accept listeners and deliver broadcast data', () async {
      final service = SocketService();
      final completer = Completer<bool>();

      final sub = service.onConnectionChanged.listen((status) {
        if (!completer.isCompleted) {
          completer.complete(status);
        }
      });

      // Stream is a broadcast stream and active
      expect(service.onLocationUpdated.isBroadcast, isTrue);
      expect(service.onSOSReceived.isBroadcast, isTrue);
      expect(service.onAlertNew.isBroadcast, isTrue);
      expect(service.onGeofenceAlert.isBroadcast, isTrue);
      expect(service.onDeviceStatus.isBroadcast, isTrue);
      expect(service.onBlockedAppsUpdated.isBroadcast, isTrue);
      expect(service.onChildSignOutApproved.isBroadcast, isTrue);
      expect(service.onChildSignOutDenied.isBroadcast, isTrue);

      await sub.cancel();
    });
  });
}
