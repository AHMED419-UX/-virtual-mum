import 'voice_helper_stub.dart'
    if (dart.library.js_interop) 'voice_helper_web.dart' as platform;

class RecordedAudio {
  final String base64Data;
  final String mimeType;

  const RecordedAudio({required this.base64Data, required this.mimeType});
}

Future<String> startVoiceRecording() => platform.startVoiceRecordingPlatform();

Future<RecordedAudio?> stopVoiceRecording() => platform.stopVoiceRecordingPlatform();

void cancelVoiceRecording() => platform.cancelVoiceRecordingPlatform();

String speakText(
  String text, {
  String? preferredLang,
  String voiceGender = 'female',
  void Function()? onEnded,
}) =>
    platform.speakTextPlatform(
      text,
      preferredLang: preferredLang,
      voiceGender: voiceGender,
      onEnded: onEnded,
    );

String playAudioBase64(
  String base64Data,
  String mimeType, {
  void Function()? onEnded,
}) =>
    platform.playAudioBase64Platform(
      base64Data,
      mimeType,
      onEnded: onEnded,
    );

void stopSpeaking() => platform.stopSpeakingPlatform();

bool downloadJsonFile(String filename, String content) =>
    platform.downloadJsonFilePlatform(filename, content);
