import 'dart:io' show Platform;

/// What the paywall and Settings call the store on this phone, and where its
/// subscriptions are managed.
class StoreInfo {
  const StoreInfo({
    required this.name,
    required this.accountName,
    required this.manageUrl,
    required this.chargeNotice,
  });

  /// "Google Play" or "the App Store".
  final String name;

  /// "Google account" or "Apple ID".
  final String accountName;
  final String manageUrl;

  /// The auto-renewal disclosure each store requires on the paywall.
  final String chargeNotice;
}

const playStoreInfo = StoreInfo(
  name: 'Google Play',
  accountName: 'Google account',
  manageUrl:
      'https://play.google.com/store/account/subscriptions'
      '?package=com.shelnova.aiinterview',
  chargeNotice:
      'Payment is charged to your Google Play account and renews '
      'automatically each period until you cancel. Cancel at least 24 '
      'hours before it renews, in Google Play under Payments and '
      'subscriptions.',
);

const appStoreInfo = StoreInfo(
  name: 'the App Store',
  accountName: 'Apple ID',
  manageUrl: 'https://apps.apple.com/account/subscriptions',
  chargeNotice:
      'Payment is charged to your Apple ID account at confirmation of '
      'purchase. The subscription renews automatically unless it is '
      'cancelled at least 24 hours before the end of the current period. '
      'Manage or cancel it in your Apple ID settings under Subscriptions.',
);

/// The store for the phone the app is running on.
StoreInfo get storeInfo => Platform.isIOS ? appStoreInfo : playStoreInfo;
