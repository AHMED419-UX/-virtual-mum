import 'seasonal_helper_stub.dart'
    if (dart.library.js_interop) 'seasonal_helper_web.dart' as platform;

String? seasonalGetStateJson() => platform.seasonalGetStateJsonPlatform();

String? seasonalSetEnabled(bool enabled) =>
    platform.seasonalSetEnabledPlatform(enabled);

String? seasonalSetOverride(String seasonOrAuto) =>
    platform.seasonalSetOverridePlatform(seasonOrAuto);
