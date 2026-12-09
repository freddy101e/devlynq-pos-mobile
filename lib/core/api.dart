import 'package:dio/dio.dart';

/// A problem the app can explain to staff: the message comes from the store
/// when it sent one, otherwise from what went wrong on the way.
class ApiException implements Exception {
  ApiException(this.message, {this.status, this.fields = const {}});

  final String message;
  final int? status;
  final Map<String, String> fields;

  bool get signedOut => status == 401;

  @override
  String toString() => message;

  factory ApiException.from(Object error) {
    if (error is ApiException) return error;
    if (error is DioException) {
      final response = error.response;
      final data = response?.data;
      final fields = <String, String>{};
      String? message;
      if (data is Map) {
        message = data['message']?.toString();
        final errors = data['errors'];
        if (errors is Map) {
          errors.forEach((key, value) {
            final first = value is List && value.isNotEmpty ? value.first : value;
            fields[key.toString()] = first.toString();
          });
          if (fields.isNotEmpty && (message == null || message.isEmpty || message.contains('(and'))) {
            message = fields.values.first;
          }
        }
      }
      if (message == null || message.isEmpty || message == 'Server Error') {
        message = switch (error.type) {
          DioExceptionType.connectionTimeout ||
          DioExceptionType.receiveTimeout ||
          DioExceptionType.sendTimeout =>
            'The store took too long to answer. Check the connection and try again.',
          DioExceptionType.connectionError => 'Can\'t reach the store. Check the internet connection.',
          DioExceptionType.badCertificate => 'The store\'s security certificate is not valid.',
          _ => response?.statusCode == 500
              ? 'The store hit an error. Try again, and tell a manager if it keeps happening.'
              : 'Something went wrong. Try again.',
        };
      }
      return ApiException(message, status: response?.statusCode, fields: fields);
    }
    return ApiException(error.toString());
  }
}

/// Development only: build with --dart-define=DEV_HOST=mystore.test to reach a
/// local store through an IP address (an Android emulator sees the PC as
/// 10.0.2.2). Every request then asks the web server for that site by name.
const devHost = String.fromEnvironment('DEV_HOST');
const devHeaders = devHost == '' ? <String, String>{} : <String, String>{'Host': devHost};

/// Development only: the address that reaches the DEV_HOST site from the device.
/// An Android emulator sees the PC as 10.0.2.2; a phone on the same network
/// needs `--dart-define=DEV_IP=<the PC's address>`.
const devIp = String.fromEnvironment('DEV_IP', defaultValue: '10.0.2.2');

/// Development only: sends an address on DEV_HOST (for example a store linked
/// as "mixsip-studio.test") to DEV_IP, because the device can't resolve local
/// .test names. The Host header still names the site. Other addresses, and
/// builds without DEV_HOST, are unchanged.
String devUrl(String url) {
  if (devHost == '') return url;
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.toLowerCase() != devHost.toLowerCase()) return url;
  return uri.replace(host: devIp).toString();
}

/// One client per linked store. The base address is the store's own address.
class Api {
  Api(String storeUrl, {String? token, void Function()? onSignedOut})
      : dio = Dio(
          BaseOptions(
            baseUrl: devUrl('${storeUrl.replaceAll(RegExp(r'/+$'), '')}/api/mobile/v1/'),
            connectTimeout: const Duration(seconds: 12),
            receiveTimeout: const Duration(seconds: 25),
            headers: {
              ...devHeaders,
              'Accept': 'application/json',
              if (token != null) 'Authorization': 'Bearer $token',
            },
          ),
        ) {
    dio.interceptors.add(
      InterceptorsWrapper(
        onError: (error, handler) {
          if (error.response?.statusCode == 401 && token != null) onSignedOut?.call();
          handler.next(error);
        },
      ),
    );
  }

  final Dio dio;

  Future<T> get<T>(String path, {Map<String, dynamic>? query}) => _run(() => dio.get<T>(path, queryParameters: query));

  Future<T> post<T>(String path, [Object? data]) => _run(() => dio.post<T>(path, data: data));

  Future<T> put<T>(String path, [Object? data]) => _run(() => dio.put<T>(path, data: data));

  Future<T> delete<T>(String path) => _run(() => dio.delete<T>(path));

  Future<T> _run<T>(Future<Response<T>> Function() call) async {
    try {
      final response = await call();
      final data = response.data;
      if (data is Map && data['status'] == 'error') {
        throw ApiException(data['message']?.toString() ?? 'Something went wrong.', status: response.statusCode);
      }
      return data as T;
    } catch (error) {
      throw ApiException.from(error);
    }
  }
}

/// Turns what staff type ("mixandsip.devlynq.com", "https://x.test/") into a
/// clean store address.
String normaliseStoreUrl(String input) {
  var text = input.trim();
  if (text.startsWith('devlynq://')) {
    final uri = Uri.tryParse(text);
    text = uri?.queryParameters['store'] ?? '';
  }
  text = text.replaceAll(RegExp(r'\s+'), '');
  if (text.isEmpty) return '';
  if (!text.startsWith(RegExp(r'https?://'))) {
    final local = RegExp(r'(\.test|\.local|localhost|^\d+\.\d+\.\d+\.\d+)(:\d+)?(/|$)').hasMatch(text);
    text = '${local ? 'http' : 'https'}://$text';
  }
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) return '';
  return '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}${uri.path.replaceAll(RegExp(r'/+$'), '')}';
}
