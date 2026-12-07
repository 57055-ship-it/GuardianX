import '../core/constants/api_constants.dart';
import '../core/services/api_client.dart';
import '../models/user_model.dart';

class AuthRepository {
  final ApiClient _apiClient;

  AuthRepository(this._apiClient);

  Future<Map<String, dynamic>> login(String email, String password) async {
    final response = await _apiClient.post(
      ApiConstants.login,
      body: {'email': email, 'password': password},
      withAuth: false,
    );
    return response;
  }

  Future<Map<String, dynamic>> register({
    required String name,
    required String email,
    required String password,
    String? familyName,
  }) async {
    final response = await _apiClient.post(
      ApiConstants.register,
      body: {
        'name': name,
        'email': email,
        'password': password,
        if (familyName != null) 'familyName': familyName,
      },
      withAuth: false,
    );
    return response;
  }

  Future<UserModel> getProfile() async {
    final response = await _apiClient.get(ApiConstants.me);
    return UserModel.fromJson(response['user']);
  }

  Future<Map<String, dynamic>> requestChildLogout() async {
    return await _apiClient.post(ApiConstants.childLogoutRequest, body: {});
  }

  Future<Map<String, dynamic>> approveChildLogout(String childId, {bool approve = true}) async {
    return await _apiClient.post(
      ApiConstants.childLogoutApprove,
      body: {
        'childId': childId,
        'approve': approve,
      },
    );
  }

  Future<Map<String, dynamic>> authorizeChildLogout({
    String? parentPassword,
    String? approvalCode,
  }) async {
    return await _apiClient.post(
      ApiConstants.childLogoutAuthorize,
      body: {
        if (parentPassword != null && parentPassword.isNotEmpty) 'parentPassword': parentPassword,
        if (approvalCode != null && approvalCode.isNotEmpty) 'approvalCode': approvalCode,
      },
    );
  }

  Future<Map<String, dynamic>> verifyParentPassword(String parentPassword) async {
    return await _apiClient.post(
      ApiConstants.parentVerify,
      body: {'parentPassword': parentPassword},
    );
  }

  Future<Map<String, dynamic>> reportTamperAttempt({
    required String reason,
    String? targetPackage,
  }) async {
    return await _apiClient.post(
      ApiConstants.tamperAlert,
      body: {
        'reason': reason,
        if (targetPackage != null && targetPackage.isNotEmpty) 'targetPackage': targetPackage,
      },
    );
  }
}
