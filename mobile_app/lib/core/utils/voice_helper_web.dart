import 'dart:convert';
import 'dart:js_interop';

import 'voice_helper.dart';

@JS('vmStartRecording')
external JSPromise<JSString>? _vmStartRecording();

@JS('vmStopRecording')
external JSPromise<JSString?>? _vmStopRecording();

@JS('vmCancelRecording')
external void _vmCancelRecording();

@JS('vmSpeakText')
external JSString _vmSpeakText(
  JSString text,
  JSString? preferredLang,
  JSString? voiceGender,
  JSFunction? onEndedCb,
);

@JS('vmPlayAudioBase64')
external JSString _vmPlayAudioBase64(
  JSString base64Audio,
  JSString mimeType,
  JSFunction? onEndedCb,
);

@JS('vmStopSpeaking')
external void _vmStopSpeaking();

@JS('vmDownloadTextFile')
external JSBoolean _vmDownloadTextFile(JSString filename, JSString content);

Future<String> startVoiceRecordingPlatform() async {
  try {
    final promise = _vmStartRecording();
    if (promise == null) return 'ERR:unsupported';
    final res = await promise.toDart;
    return res.toDart;
  } catch (_) {
    return 'ERR:unavailable';
  }
}

Future<RecordedAudio?> stopVoiceRecordingPlatform() async {
  try {
    final promise = _vmStopRecording();
    if (promise == null) return null;
    final res = await promise.toDart;
    final raw = res?.toDart;
    if (raw == null || raw.isEmpty) return null;
    final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    final b64 = (map['base64'] as String?) ?? '';
    final mime = (map['mimeType'] as String?) ?? 'audio/webm';
    if (b64.isEmpty) return null;
    return RecordedAudio(base64Data: b64, mimeType: mime);
  } catch (_) {
    return null;
  }
}

void cancelVoiceRecordingPlatform() {
  try {
    _vmCancelRecording();
  } catch (_) {}
}

String speakTextPlatform(
  String text, {
  String? preferredLang,
  String voiceGender = 'female',
  void Function()? onEnded,
}) {
  try {
    return _vmSpeakText(
      text.toJS,
      preferredLang?.toJS,
      voiceGender.toJS,
      onEnded?.toJS,
    ).toDart;
  } catch (_) {
    return 'ERR:unavailable';
  }
}

String playAudioBase64Platform(
  String base64Data,
  String mimeType, {
  void Function()? onEnded,
}) {
  try {
    return _vmPlayAudioBase64(
      base64Data.toJS,
      mimeType.toJS,
      onEnded?.toJS,
    ).toDart;
  } catch (_) {
    return 'ERR:unavailable';
  }
}

void stopSpeakingPlatform() {
  try {
    _vmStopSpeaking();
  } catch (_) {}
}

bool downloadJsonFilePlatform(String filename, String content) {
  try {
    return _vmDownloadTextFile(filename.toJS, content.toJS).toDart;
  } catch (_) {
    return false;
  }
}
