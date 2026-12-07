import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as socket_io;
import '../constants/api_constants.dart';

/// Reusable Socket.IO Real-Time Service for GuardianX Parent & Child devices
class SocketService {
  static final SocketService _instance = SocketService._internal();
  factory SocketService() => _instance;
  SocketService._internal();

  socket_io.Socket? _socket;
  bool _isConnected = false;
  String? _socketId;

  // Stream Controllers for real-time events
  final _connectionStateController = StreamController<bool>.broadcast();
  final _locationUpdatedController = StreamController<Map<String, dynamic>>.broadcast();
  final _locationRequestController = StreamController<Map<String, dynamic>>.broadcast();
  final _locationErrorController = StreamController<Map<String, dynamic>>.broadcast();
  final _sosReceivedController = StreamController<Map<String, dynamic>>.broadcast();
  final _sosAcknowledgedController = StreamController<Map<String, dynamic>>.broadcast();
  final _sosResolvedController = StreamController<Map<String, dynamic>>.broadcast();
  final _geofenceAlertController = StreamController<Map<String, dynamic>>.broadcast();
  final _alertNewController = StreamController<Map<String, dynamic>>.broadcast();
  final _alertUpdatedController = StreamController<Map<String, dynamic>>.broadcast();
  final _deviceStatusController = StreamController<Map<String, dynamic>>.broadcast();
  final _blockedAppsUpdatedController = StreamController<Map<String, dynamic>>.broadcast();
  final _childSignOutApprovedController = StreamController<Map<String, dynamic>>.broadcast();
  final _childSignOutDeniedController = StreamController<Map<String, dynamic>>.broadcast();
  final _sessionReadyController = StreamController<Map<String, dynamic>>.broadcast();

  // Public Getters
  bool get isConnected => _isConnected && (_socket?.connected ?? false);
  String? get socketId => _socketId ?? _socket?.id;

  // Event Streams
  Stream<bool> get onConnectionChanged => _connectionStateController.stream;
  Stream<Map<String, dynamic>> get onLocationUpdated => _locationUpdatedController.stream;
  Stream<Map<String, dynamic>> get onLocationRequest => _locationRequestController.stream;
  Stream<Map<String, dynamic>> get onLocationError => _locationErrorController.stream;
  Stream<Map<String, dynamic>> get onSOSReceived => _sosReceivedController.stream;
  Stream<Map<String, dynamic>> get onSOSAcknowledged => _sosAcknowledgedController.stream;
  Stream<Map<String, dynamic>> get onSOSResolved => _sosResolvedController.stream;
  Stream<Map<String, dynamic>> get onGeofenceAlert => _geofenceAlertController.stream;
  Stream<Map<String, dynamic>> get onAlertNew => _alertNewController.stream;
  Stream<Map<String, dynamic>> get onAlertUpdated => _alertUpdatedController.stream;
  Stream<Map<String, dynamic>> get onDeviceStatus => _deviceStatusController.stream;
  Stream<Map<String, dynamic>> get onBlockedAppsUpdated => _blockedAppsUpdatedController.stream;
  Stream<Map<String, dynamic>> get onChildSignOutApproved => _childSignOutApprovedController.stream;
  Stream<Map<String, dynamic>> get onChildSignOutDenied => _childSignOutDeniedController.stream;
  Stream<Map<String, dynamic>> get onSessionReady => _sessionReadyController.stream;

  /// Connect to the Socket.IO server with JWT authentication
  void connect(String token, {String? customUrl}) {
    if (token.isEmpty) {
      debugPrint('[SocketService] Empty token provided. Cannot initialize socket connection.');
      return;
    }

    if (_socket != null && _isConnected) {
      debugPrint('[SocketService] Active socket connection already established.');
      return;
    }

    // Clean any stale socket instance
    disconnect();

    final serverUrl = customUrl ?? ApiConstants.socketUrl;
    debugPrint('[SocketService] Initializing connection to: $serverUrl');

    try {
      _socket = socket_io.io(
        serverUrl,
        socket_io.OptionBuilder()
            .setTransports(['websocket'])
            .disableAutoConnect()
            .enableReconnection()
            .setReconnectionAttempts(99999)
            .setReconnectionDelay(2000)
            .setReconnectionDelayMax(10000)
            .setAuth({'token': token})
            .build(),
      );

      // Lifecycle handlers
      _socket!.onConnect((_) {
        _isConnected = true;
        _socketId = _socket?.id;
        debugPrint('[SocketService] Connected. Socket ID: $_socketId');
        _connectionStateController.add(true);
      });

      _socket!.onDisconnect((reason) {
        _isConnected = false;
        debugPrint('[SocketService] Disconnected. Reason: $reason');
        _connectionStateController.add(false);
      });

      _socket!.onConnectError((err) {
        _isConnected = false;
        debugPrint('[SocketService] Connection error: $err');
        _connectionStateController.add(false);
      });

      _socket!.onError((err) {
        debugPrint('[SocketService] Socket error: $err');
      });

      // Session Ready (emitted by backend after family rooms are joined)
      _socket!.on('session:ready', (data) {
        debugPrint('[SocketService] Session ready: $data');
        if (data is Map) {
          _sessionReadyController.add(Map<String, dynamic>.from(data));
        }
      });

      // Location Tracking
      _socket!.on('location:updated', (data) {
        if (data is Map) {
          _locationUpdatedController.add(Map<String, dynamic>.from(data));
        }
      });

      _socket!.on('location:request', (data) {
        if (data is Map) {
          _locationRequestController.add(Map<String, dynamic>.from(data));
        }
      });

      _socket!.on('location:error', (data) {
        if (data is Map) {
          _locationErrorController.add(Map<String, dynamic>.from(data));
        }
      });

      // SOS Emergency
      _socket!.on('sos:received', (data) {
        if (data is Map) {
          _sosReceivedController.add(Map<String, dynamic>.from(data));
        }
      });

      _socket!.on('sos:acknowledged', (data) {
        if (data is Map) {
          _sosAcknowledgedController.add(Map<String, dynamic>.from(data));
        }
      });

      _socket!.on('sos:resolved', (data) {
        if (data is Map) {
          _sosResolvedController.add(Map<String, dynamic>.from(data));
        }
      });

      // Geofence Events
      _socket!.on('geofence:alert', (data) {
        if (data is Map) {
          _geofenceAlertController.add(Map<String, dynamic>.from(data));
        }
      });

      _socket!.on('geofence:entered', (data) {
        if (data is Map) {
          _geofenceAlertController.add(Map<String, dynamic>.from(data));
        }
      });

      _socket!.on('geofence:exited', (data) {
        if (data is Map) {
          _geofenceAlertController.add(Map<String, dynamic>.from(data));
        }
      });

      // Alerts
      _socket!.on('alert:new', (data) {
        if (data is Map) {
          _alertNewController.add(Map<String, dynamic>.from(data));
        }
      });

      _socket!.on('alert:updated', (data) {
        if (data is Map) {
          _alertUpdatedController.add(Map<String, dynamic>.from(data));
        }
      });

      // Device Status
      _socket!.on('device:status', (data) {
        if (data is Map) {
          _deviceStatusController.add(Map<String, dynamic>.from(data));
        }
      });

      // App Blocking Real-Time Sync
      _socket!.on('usage:blocked-apps-updated', (data) {
        if (data is Map) {
          _blockedAppsUpdatedController.add(Map<String, dynamic>.from(data));
        }
      });

      // Child Sign-Out Parent Authorization Real-Time Sync
      _socket!.on('child:signout-approved', (data) {
        if (data is Map) {
          _childSignOutApprovedController.add(Map<String, dynamic>.from(data));
        }
      });

      _socket!.on('child:signout-denied', (data) {
        if (data is Map) {
          _childSignOutDeniedController.add(Map<String, dynamic>.from(data));
        }
      });

      _socket!.connect();
    } catch (e) {
      debugPrint('[SocketService] Error initializing socket: $e');
    }
  }

  /// Emit location update from child device to backend
  Future<Map<String, dynamic>?> emitLocationUpdate(Map<String, dynamic> payload) {
    final completer = Completer<Map<String, dynamic>?>();
    if (_socket == null || !_isConnected) {
      return Future.value(null);
    }

    try {
      _socket!.emitWithAck('location:update', payload, ack: (data) {
        if (data is Map) {
          completer.complete(Map<String, dynamic>.from(data));
        } else {
          completer.complete({'success': true});
        }
      });
    } catch (e) {
      completer.complete(null);
    }

    return completer.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () => null,
    );
  }

  /// Parent requests immediate location refresh from child device
  Future<bool> requestLocation({required String childId}) {
    final completer = Completer<bool>();
    if (_socket == null || !_isConnected) {
      return Future.value(false);
    }

    try {
      _socket!.emitWithAck('location:request', {'childId': childId}, ack: (data) {
        final success = data is Map ? (data['success'] == true) : true;
        completer.complete(success);
      });
    } catch (e) {
      completer.complete(false);
    }

    return completer.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () => false,
    );
  }

  /// Child triggers emergency distress SOS signal
  Future<Map<String, dynamic>?> emitSOS(Map<String, dynamic> payload) {
    final completer = Completer<Map<String, dynamic>?>();
    if (_socket == null || !_isConnected) {
      return Future.value(null);
    }

    try {
      _socket!.emitWithAck('sos:trigger', payload, ack: (data) {
        if (data is Map) {
          completer.complete(Map<String, dynamic>.from(data));
        } else {
          completer.complete({'success': true});
        }
      });
    } catch (e) {
      completer.complete(null);
    }

    return completer.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () => null,
    );
  }

  /// Parent acknowledges active SOS event
  void emitSOSAcknowledge(String sosId) {
    _socket?.emit('sos:acknowledged', {'sosId': sosId});
  }

  /// Parent resolves active SOS event
  void emitSOSResolve(String sosId, {String? resolutionNotes}) {
    _socket?.emit('sos:resolved', {
      'sosId': sosId,
      if (resolutionNotes != null) 'resolutionNotes': resolutionNotes,
    });
  }

  /// Mark alert as read in real time
  void emitAlertRead(String alertId) {
    _socket?.emit('alert:read', {'alertId': alertId});
  }

  /// Send device heartbeat
  void emitHeartbeat(Map<String, dynamic> payload) {
    _socket?.emit('device:heartbeat', payload);
  }

  /// Register FCM push notification token with backend
  void emitRegisterToken({
    required String fcmToken,
    String? platform,
    String? deviceIdentifier,
  }) {
    _socket?.emit('device:register-token', {
      'fcmToken': fcmToken,
      if (platform != null) 'platform': platform,
      if (deviceIdentifier != null) 'deviceIdentifier': deviceIdentifier,
    });
  }

  /// Cleanly disconnect and remove all socket listeners
  void disconnect() {
    if (_socket != null) {
      debugPrint('[SocketService] Disconnecting and cleaning socket listeners.');
      try {
        _socket!.clearListeners();
        _socket!.disconnect();
        _socket!.dispose();
      } catch (e) {
        debugPrint('[SocketService] Error during disconnect: $e');
      }
      _socket = null;
    }
    _isConnected = false;
    _socketId = null;
  }

  /// Dispose all controllers when application terminates
  void dispose() {
    disconnect();
    _connectionStateController.close();
    _locationUpdatedController.close();
    _locationRequestController.close();
    _locationErrorController.close();
    _sosReceivedController.close();
    _sosAcknowledgedController.close();
    _sosResolvedController.close();
    _geofenceAlertController.close();
    _alertNewController.close();
    _alertUpdatedController.close();
    _deviceStatusController.close();
    _blockedAppsUpdatedController.close();
    _childSignOutApprovedController.close();
    _childSignOutDeniedController.close();
    _sessionReadyController.close();
  }
}
