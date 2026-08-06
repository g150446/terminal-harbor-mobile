import 'package:flutter/services.dart';

class HarborSpeechResult {
  const HarborSpeechResult({
    required this.transcript,
    this.alternatives = const [],
    this.confidences = const [],
  });

  final String transcript;
  final List<String> alternatives;
  final List<double> confidences;

  factory HarborSpeechResult.fromMap(Map<Object?, Object?> map) {
    final alternatives = (map['alternatives'] as List<Object?>? ?? const [])
        .whereType<String>()
        .toList(growable: false);
    final transcript =
        map['transcript'] as String? ??
        (alternatives.isEmpty ? '' : alternatives.first);
    return HarborSpeechResult(
      transcript: transcript,
      alternatives: alternatives,
      confidences: (map['confidences'] as List<Object?>? ?? const [])
          .whereType<num>()
          .map((value) => value.toDouble())
          .toList(growable: false),
    );
  }
}

class HarborSpeechRecognizer {
  const HarborSpeechRecognizer();

  static const channel = MethodChannel('ai.terminalharbor/speech');

  Future<HarborSpeechResult> startListening({
    required List<String> hints,
    required String languageTag,
  }) async {
    final result = await channel.invokeMapMethod<Object?, Object?>(
      'startListening',
      {'hints': hints, 'languageTag': languageTag},
    );
    if (result == null) {
      throw PlatformException(
        code: 'empty_result',
        message: 'Speech recognition returned no result',
      );
    }
    return HarborSpeechResult.fromMap(result);
  }

  Future<void> stopListening() => channel.invokeMethod<void>('stopListening');
}
