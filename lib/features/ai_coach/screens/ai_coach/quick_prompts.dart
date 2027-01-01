part of 'screen.dart';

extension _QuickPrompts on _AiCoachScreenState {
  /// Chips to start with, while the chat holds only the greeting. They scroll
  /// sideways; each has its own dark ground over the picture.
  Widget _buildQuickPrompts() {
    final prompts = ref.watch(contextualPromptsProvider);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Row(
        children: [
          for (final prompt in prompts)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: CoachGround(
                radius: AppRadius.pill,
                child: PromptChip(
                  label: prompt,
                  onTap: () => _sendMessage(prompt),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
