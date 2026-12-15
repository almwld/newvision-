class GazeSampleModel {
  const GazeSampleModel({
    required this.xPx,
    required this.yPx,
    required this.confidence,
    required this.isBlinking,
    required this.timestampNs,
    this.yawDegrees,
    this.pitchDegrees,
    this.gazeConfidence,
  });

  final double xPx;
  final double yPx;
  final double confidence;
  final bool isBlinking;
  final int timestampNs;
  final double? yawDegrees;
  final double? pitchDegrees;
  final double? gazeConfidence;

  factory GazeSampleModel.fromMap(Map<String, dynamic> map) {
    return GazeSampleModel(
      xPx: (map['xPx'] as num).toDouble(),
      yPx: (map['yPx'] as num).toDouble(),
      confidence: (map['confidence'] as num).toDouble(),
      isBlinking: map['isBlinking'] == true,
      timestampNs: (map['timestampNs'] as num).toInt(),
      yawDegrees: (map['yawDegrees'] as num?)?.toDouble(),
      pitchDegrees: (map['pitchDegrees'] as num?)?.toDouble(),
      gazeConfidence: (map['gazeConfidence'] as num?)?.toDouble(),
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'xPx': xPx,
        'yPx': yPx,
        'confidence': confidence,
        'isBlinking': isBlinking,
        'timestampNs': timestampNs,
        if (yawDegrees != null) 'yawDegrees': yawDegrees,
        if (pitchDegrees != null) 'pitchDegrees': pitchDegrees,
        if (gazeConfidence != null) 'gazeConfidence': gazeConfidence,
      };
}
