// lib/flashcard_model.dart
import 'package:hive/hive.dart';

part 'flashcard_model.g.dart'; // <-- don't import .g.dart, use `part`

@HiveType(typeId: 0)
class Flashcard extends HiveObject {
  @HiveField(0)
  String question;

  @HiveField(1)
  String answer;

  @HiveField(2)
  DateTime lastReviewed;

  // store duration as seconds because Hive doesn't store Duration directly
  @HiveField(3)
  int intervalSeconds;

  Flashcard({
    required this.question,
    required this.answer,
    DateTime? lastReviewed,
    Duration? interval,
  })  : lastReviewed = lastReviewed ?? DateTime.now(),
        intervalSeconds = interval?.inSeconds ?? 0;

  Duration get interval => Duration(seconds: intervalSeconds);
  set interval(Duration d) => intervalSeconds = d.inSeconds;

  bool get isDue => DateTime.now().isAfter(lastReviewed.add(interval));

  String get timeRemaining {
    final diff = lastReviewed.add(interval).difference(DateTime.now());
    if (diff.isNegative) return "Due now";
    if (diff.inDays > 0) return "${diff.inDays} day${diff.inDays > 1 ? 's' : ''}";
    if (diff.inHours > 0) return "${diff.inHours}h ${diff.inMinutes % 60}m";
    if (diff.inMinutes > 0) return "${diff.inMinutes}m ${diff.inSeconds % 60}s";
    return "${diff.inSeconds}s";
  }

  void applyRating(String rating) {
    switch (rating) {
      case 'again':
        interval = Duration(minutes: 1);
        break;
      case 'hard':
        interval = Duration(minutes: 6);
        break;
      case 'good':
        interval = Duration(minutes: 10);
        break;
      case 'easy':
        interval = Duration(days: 4);
        break;
    }
    lastReviewed = DateTime.now();
  }
}
