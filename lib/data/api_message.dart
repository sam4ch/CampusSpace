import 'dart:convert';

import 'package:http/http.dart' as http;

String apiMessage(http.Response response, {bool signingIn = false}) {
  try {
    final body =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final error = body['error'] as Map<String, dynamic>;
    return switch (error['code']) {
      'UNAUTHORIZED' =>
        signingIn
            ? 'Неверный email или пароль'
            : 'Сессия истекла. Войдите снова',
      'EMAIL_TAKEN' => 'Аккаунт с этим email уже существует',
      'VALIDATION_ERROR' => 'Отправленные данные недействительны',
      'NOT_FOUND' => 'Запись не существует',
      'FORBIDDEN' => 'Недостаточно прав для этого действия',
      'BOOKING_CONFLICT' => 'Помещение уже занято в выбранное время',
      'INVALID_STATUS' => 'Это действие недоступно для текущего статуса заявки',
      'ROOM_IN_USE' => 'Помещение связано с существующими заявками',
      'BOOKING_ACTIVE' => 'Сначала отмените активную заявку',
      _ => 'Ошибка сервера (${response.statusCode})',
    };
  } on FormatException {
    return 'Ошибка сервера (${response.statusCode})';
  } on TypeError {
    return 'Ошибка сервера (${response.statusCode})';
  }
}
