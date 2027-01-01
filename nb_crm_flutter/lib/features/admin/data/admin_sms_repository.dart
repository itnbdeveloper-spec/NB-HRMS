import '../../../core/network/dio_client.dart';

class AdminSmsRepository {
  AdminSmsRepository({required DioClient dioClient}) : _dio = dioClient;

  final DioClient _dio;

  Future<Map<String, dynamic>> getConfig() async {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'admin/sms/config',
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<Map<String, dynamic>> updateConfig(Map<String, dynamic> config) async {
    return _dio.putEnvelope<Map<String, dynamic>>(
      'admin/sms/config',
      data: config,
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<Map<String, dynamic>> getVisitorMessageTemplates() async {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'visitors/config',
      parse: (raw) {
        final map = Map<String, dynamic>.from(raw as Map? ?? {});
        final templates = map['messageTemplates'] ?? map['message_templates'];
        if (templates is Map) return Map<String, dynamic>.from(templates);
        return <String, dynamic>{};
      },
    );
  }

  Future<void> updateVisitorSmsTemplates({
    required String smsCheckInTemplate,
    required String smsScheduleTemplate,
  }) async {
    await _dio.patchEnvelope<Map<String, dynamic>>(
      'visitors/config',
      data: {
        'messageTemplates': {
          'smsCheckInTemplate': smsCheckInTemplate,
          'smsScheduleTemplate': smsScheduleTemplate,
        },
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }
}
