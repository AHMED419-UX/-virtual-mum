import 'voice_helper.dart';

Future<String> startVoiceRecordingPlatform() async =>
    'INFO:استخدم زر الميكروفون في كيبورد الموبايل للإملاء الصوتي السريع 🎙️';

Future<RecordedAudio?> stopVoiceRecordingPlatform() async => null;

void cancelVoiceRecordingPlatform() {}

String speakTextPlatform(
  String text, {
  String? preferredLang,
  String voiceGender = 'female',
  void Function()? onEnded,
}) =>
    'النطق الصوتي متاح حالياً في متصفح الويب 🌐';

String playAudioBase64Platform(
  String base64Data,
  String mimeType, {
  void Function()? onEnded,
}) =>
    'ERR:unsupported';

void stopSpeakingPlatform() {}

bool downloadJsonFilePlatform(String filename, String content) => false;
