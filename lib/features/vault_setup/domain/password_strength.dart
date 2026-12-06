enum PasswordStrengthLevel { weak, fair, good, strong }

/// Result of evaluating master password strength client-side before submission.
final class PasswordStrengthAssessment {
  const PasswordStrengthAssessment({
    required this.level,
    required this.score,
    required this.meetsMinLength,
  });

  final PasswordStrengthLevel level;

  /// Normalized progress value in `[0.0, 1.0]`.
  final double score;

  final bool meetsMinLength;
}

/// Pure, stateless master password strength evaluator matching Sahayak's
/// 12-character minimum policy.
abstract final class PasswordStrengthEvaluator {
  static const int minMasterPasswordLength = 12;

  static PasswordStrengthAssessment evaluate(String password) {
    final length = password.length;
    final meetsMin = length >= minMasterPasswordLength;

    if (length == 0) {
      return const PasswordStrengthAssessment(
        level: PasswordStrengthLevel.weak,
        score: 0,
        meetsMinLength: false,
      );
    }

    var points = 0;
    if (length >= 8) points += 1;
    if (length >= minMasterPasswordLength) points += 2;
    if (length >= 16) points += 2;
    if (length >= 22) points += 1;

    final hasLower = RegExp('[a-z]').hasMatch(password);
    final hasUpper = RegExp('[A-Z]').hasMatch(password);
    final hasDigit = RegExp('[0-9]').hasMatch(password);
    final hasSymbol = RegExp('[^A-Za-z0-9]').hasMatch(password);
    final classes =
        (hasLower ? 1 : 0) +
        (hasUpper ? 1 : 0) +
        (hasDigit ? 1 : 0) +
        (hasSymbol ? 1 : 0);

    if (classes >= 2) points += 1;
    if (classes >= 3) points += 1;
    if (classes >= 4) points += 1;

    if (!meetsMin) {
      return PasswordStrengthAssessment(
        level: PasswordStrengthLevel.weak,
        score: (length / minMasterPasswordLength) * 0.35,
        meetsMinLength: false,
      );
    }

    if (points <= 4) {
      return const PasswordStrengthAssessment(
        level: PasswordStrengthLevel.fair,
        score: 0.5,
        meetsMinLength: true,
      );
    }
    if (points <= 6) {
      return const PasswordStrengthAssessment(
        level: PasswordStrengthLevel.good,
        score: 0.78,
        meetsMinLength: true,
      );
    }
    return const PasswordStrengthAssessment(
      level: PasswordStrengthLevel.strong,
      score: 1,
      meetsMinLength: true,
    );
  }
}
