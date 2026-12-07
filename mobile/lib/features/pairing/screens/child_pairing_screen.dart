import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/api_client.dart';
import '../../../core/services/device_service.dart';
import '../../../core/services/storage_service.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/pairing_provider.dart';
import '../../shared/widgets/custom_button.dart';
import '../../shared/widgets/custom_text_field.dart';
import '../../child/child_shell.dart';
import 'qr_scanner_screen.dart';

class ChildPairingScreen extends StatefulWidget {
  const ChildPairingScreen({super.key});

  @override
  State<ChildPairingScreen> createState() => _ChildPairingScreenState();
}

class _ChildPairingScreenState extends State<ChildPairingScreen> {
  final _codeController = TextEditingController();
  final _deviceNameController = TextEditingController(text: "Child's Smartphone");
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _codeController.dispose();
    _deviceNameController.dispose();
    super.dispose();
  }

  Future<void> _openQrScanner() async {
    final scannedCode = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const QrScannerScreen()),
    );

    if (scannedCode != null && scannedCode.isNotEmpty && mounted) {
      setState(() {
        _codeController.text = scannedCode;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('QR Code detected ($scannedCode). Linking device...'),
          backgroundColor: AppColors.secondary,
          duration: const Duration(seconds: 2),
        ),
      );
      _handlePairing();
    }
  }

  void _handlePairing() async {
    if (!_formKey.currentState!.validate()) return;

    final pairingProvider = Provider.of<PairingProvider>(context, listen: false);
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final storageService = Provider.of<StorageService>(context, listen: false);

    final platformStr = kIsWeb
        ? 'web'
        : (Platform.isAndroid ? 'android' : (Platform.isIOS ? 'ios' : 'mobile'));

    final apiClient = Provider.of<ApiClient>(context, listen: false);
    final battery = await DeviceService(apiClient).getBatteryLevel();

    final result = await pairingProvider.joinCode(
      code: _codeController.text.trim().toUpperCase(),
      deviceName: _deviceNameController.text.trim(),
      deviceIdentifier: storageService.deviceIdentifier,
      platform: platformStr,
      batteryLevel: battery,
    );

    if (result != null && mounted) {
      final tokens = result['tokens'];
      final child = result['child'];

      await authProvider.setChildSession(
        accessToken: tokens['accessToken'],
        refreshToken: tokens['refreshToken'],
        childId: child['childProfileId'] ?? child['id'],
        childName: child['name'],
        tenantId: child['tenantId'],
      );

      if (!mounted) return;

      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const ChildShell()),
        (route) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pairingProvider = Provider.of<PairingProvider>(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Pair Device')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.secondary.withOpacity(0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.phonelink_setup,
                      size: 56,
                      color: AppColors.secondary,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Pair Child Device',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Scan the QR code from your parent\'s GuardianX app or web portal, or enter the 6-character code manually.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey),
                ),
                const SizedBox(height: 24),

                // Quick QR Code Scan CTA
                if (!kIsWeb) ...[
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(54),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: pairingProvider.isLoading ? null : _openQrScanner,
                    icon: const Icon(Icons.qr_code_scanner, size: 22),
                    label: const Text(
                      'Scan Parent QR Code',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      const Expanded(child: Divider()),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          'OR ENTER CODE MANUALLY',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Colors.grey.shade600,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                      const Expanded(child: Divider()),
                    ],
                  ),
                  const SizedBox(height: 20),
                ],

                if (pairingProvider.error != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.critical.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      pairingProvider.error!,
                      style: const TextStyle(color: AppColors.critical, fontSize: 13),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                CustomTextField(
                  controller: _codeController,
                  label: 'Pairing Code',
                  hint: 'e.g. GX89A2',
                  keyboardType: TextInputType.text,
                  prefixIcon: const Icon(Icons.key_outlined),
                  validator: (val) =>
                      val == null || val.trim().length != 6 ? 'Enter valid 6-character code' : null,
                ),
                const SizedBox(height: 16),
                CustomTextField(
                  controller: _deviceNameController,
                  label: 'Device Name',
                  hint: "Child's Phone",
                  prefixIcon: const Icon(Icons.phone_android),
                  validator: (val) => val == null || val.isEmpty ? 'Please enter device name' : null,
                ),
                const SizedBox(height: 28),
                CustomButton(
                  text: 'Verify Code & Link Device',
                  onPressed: _handlePairing,
                  backgroundColor: AppColors.secondary,
                  isLoading: pairingProvider.isLoading,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
