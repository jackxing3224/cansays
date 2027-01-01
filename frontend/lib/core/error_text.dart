import 'package:flutter/widgets.dart';

import '../l10n/app_localizations.dart';
import 'api_client.dart';

/// Convert API error codes into friendly, localized messages.
String localizedError(BuildContext context, Object error) {
  if (error is! ApiException) return context.tr('generic_error');
  switch (error.code) {
    case 'NETWORK_ERROR':
    case 'NETWORK_TIMEOUT':
      return context.tr('network_error');
    case 'CODE_TOO_FREQUENT':
      return context.tr('err_code_too_frequent', {'seconds': error.retryAfter ?? 60});
    case 'CODE_INCORRECT':
      return context.tr('err_code_incorrect');
    case 'CODE_EXPIRED':
      return context.tr('err_code_expired');
    case 'CODE_INVALID':
      return context.tr('err_code_invalid');
    case 'CODE_TOO_MANY_ATTEMPTS':
      return context.tr('err_code_too_many');
    case 'EMAIL_ALREADY_REGISTERED':
      return context.tr('err_email_registered');
    case 'ACCOUNT_NOT_FOUND':
      return context.tr('err_account_not_found');
    case 'INVALID_CREDENTIALS':
      return context.tr('err_invalid_credentials');
    case 'EMAIL_SEND_FAILED':
      return context.tr('err_email_send_failed');
    case 'WEAK_PASSWORD':
      return context.tr('err_weak_password');
    case 'UNAUTHORIZED':
      return context.tr('err_unauthorized');
    case 'TOO_MANY_STREAMS':
      return context.tr('err_too_many_streams');
    case 'FILE_TOO_LARGE':
      return context.tr('err_file_too_large');
    case 'NOT_PLAYABLE':
      return context.tr('err_not_playable');
    case 'STREAM_NOT_READY':
      return context.tr('err_stream_not_ready');
    case 'STREAM_TIMEOUT':
      return context.tr('watch_timeout_title');
    default:
      if (error.statusCode == 0) return context.tr('network_error');
      return context.tr('generic_error');
  }
}
