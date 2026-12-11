import 'voice_helper.dart';

Future<String> startVoiceRecordingPlatform() async =>
    'ERR:تسجيل الصوت متاح في متصفح الويب أو عبر إضافة الموبايل';

Future<RecordedAudio?> stopVoiceRecordingPlatform() async => null;

void cancelVoiceRecordingPlatform() {}

String speakTextPlatform(
  String text, {
  String? preferredLang,
  String voiceGender = 'female',
  void Function()? onEnded,
}) =>
    'ERR:unsupported';

String playAudioBase64Platform(
  String base64Data,
  String mimeType, {
  void Function()? onEnded,
}) =>
    'ERR:unsupported';

void stopSpeakingPlatform() {}

bool downloadJsonFilePlatform(String filename, String content) => false;
