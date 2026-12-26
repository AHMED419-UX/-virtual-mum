import 'dart:js_interop';

@JS('vmSeasonGetStateJson')
external JSString? _vmSeasonGetStateJson();

@JS('vmSeasonSetEnabled')
external JSString? _vmSeasonSetEnabled(JSBoolean enabled);

@JS('vmSeasonSetOverride')
external JSString? _vmSeasonSetOverride(JSString seasonOrAuto);

String? seasonalGetStateJsonPlatform() {
  try {
    return _vmSeasonGetStateJson()?.toDart;
  } catch (_) {
    return null;
  }
}

String? seasonalSetEnabledPlatform(bool enabled) {
  try {
    return _vmSeasonSetEnabled(enabled.toJS)?.toDart;
  } catch (_) {
    return null;
  }
}

String? seasonalSetOverridePlatform(String seasonOrAuto) {
  try {
    return _vmSeasonSetOverride(seasonOrAuto.toJS)?.toDart;
  } catch (_) {
    return null;
  }
}
