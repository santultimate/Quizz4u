import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

enum AnswerState { idle, eliminated, correct, wrong, dimmed }

/// Une proposition de réponse. La couleur est toujours doublée d'une icône.
class QuizAnswerTile extends StatelessWidget {
  final String letter;
  final String text;
  final AnswerState state;
  final VoidCallback? onTap;

  const QuizAnswerTile({
    super.key,
    required this.letter,
    required this.text,
    required this.state,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final (background, foreground, icon) = switch (state) {
      AnswerState.idle => (Colors.white, AppColors.textPrimary, null),
      AnswerState.correct => (
          const Color(0xFF2E7D32),
          Colors.white,
          Icons.check_circle
        ),
      AnswerState.wrong => (
          const Color(0xFFC62828),
          Colors.white,
          Icons.cancel
        ),
      AnswerState.dimmed || AnswerState.eliminated => (
          Colors.white,
          AppColors.textPrimary,
          null
        ),
    };
    final faded =
        state == AnswerState.dimmed || state == AnswerState.eliminated;

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 250),
      opacity: state == AnswerState.eliminated
          ? 0.2
          : faded
              ? 0.55
              : 1,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: state == AnswerState.idle ? onTap : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 30,
                    child: icon != null
                        ? Icon(icon, color: foreground)
                        : Text(
                            letter,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: AppColors.primary,
                            ),
                          ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      text,
                      style: TextStyle(
                        fontSize: 17,
                        height: 1.25,
                        color: foreground,
                        fontWeight: FontWeight.w600,
                        decoration: state == AnswerState.eliminated
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
