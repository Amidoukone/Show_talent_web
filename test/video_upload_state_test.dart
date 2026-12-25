import 'package:flutter_test/flutter_test.dart';
import 'package:show_talent/models/video.dart';

void main() {
  const approved = {
    'optimized': true,
    'status': 'ready',
    'moderationStatus': 'approved',
    'isPublic': true,
  };
  test(
    'Une vidéo historique reste lisible et son audience explicite prime',
    () {
      expect(Video.fromMap(approved).isApprovedPublic, isTrue);
      final restricted = Video.fromMap({
        ...approved,
        'publicFeedVisible': false,
      });
      expect(
        Video.fromMap(restricted.toMap()).audienceLabel,
        'Diffusion restreinte',
      );
    },
  );
  test('Le portail attend la finalisation et la décision de diffusion', () {
    final modern = {...approved, 'uploadPolicyVersion': 2};
    expect(Video.fromMap(modern).readyForReview, isFalse);
    final complete = {
      ...modern,
      'finalizedAt': DateTime.now(),
      'mediaDurationSeconds': 360,
      'uploadFileSizeBytes': 157286400,
    };
    expect(Video.fromMap(complete).isApprovedPublic, isFalse);
    final video = Video.fromMap({...complete, 'publicFeedVisible': true});
    expect(Video.fromMap(video.toMap()).isApprovedPublic, isTrue);
    expect(video.mediaSummary, '150.0 Mo · 360 s');
  });
}
