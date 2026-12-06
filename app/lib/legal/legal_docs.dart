import 'package:flutter/material.dart';

import '../config/api_config.dart';
import 'legal_web_page.dart';

const kUserAgreementTitle = '用户协议';
const kPrivacyPolicyTitle = '隐私政策';

/// 备案 / 上架用的公开协议页（Nginx `/legal/`）。
class LegalUrls {
  static String get userAgreement =>
      '${ApiConfig.baseUrl}/legal/user-agreement.html';

  static String get privacyPolicy =>
      '${ApiConfig.baseUrl}/legal/privacy-policy.html';
}

/// 在应用内打开协议页，不跳转系统浏览器。
Future<void> openLegalUrl(
  BuildContext context, {
  required String url,
  String fallbackLabel = '协议页面',
}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => LegalWebPage(title: fallbackLabel, url: url),
    ),
  );
}

Future<void> openUserAgreement(BuildContext context) {
  return openLegalUrl(
    context,
    url: LegalUrls.userAgreement,
    fallbackLabel: kUserAgreementTitle,
  );
}

Future<void> openPrivacyPolicy(BuildContext context) {
  return openLegalUrl(
    context,
    url: LegalUrls.privacyPolicy,
    fallbackLabel: kPrivacyPolicyTitle,
  );
}
