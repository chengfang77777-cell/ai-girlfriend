import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../domain/companion/voice_input.dart' show VoiceInputState;

/// 输入框旁边的麦克风：点一下开始说，再点一下发送；也可以按住说话键。
class MicButton extends StatelessWidget {
  const MicButton({
    super.key,
    required this.state,
    required this.onPressed,
    this.talkKey = '',
  });

  final VoiceInputState state;
  final VoidCallback? onPressed;

  /// 按键说话是哪个键；关掉了就是空的
  final String talkKey;

  @override
  Widget build(BuildContext context) {
    final recording = state == VoiceInputState.recording;
    return SizedBox(
      width: 40,
      height: 46,
      child: IconButton(
        key: const Key('mic-button'),
        tooltip: recording
            ? '点一下结束并发送'
            : talkKey.isEmpty
                ? '语音输入'
                : '语音输入（也可以按住 $talkKey 说话）',
        style: recording
            ? IconButton.styleFrom(
                backgroundColor: AppTheme.angry.withOpacity(.14))
            : null,
        onPressed: onPressed,
        icon: Icon(
            switch (state) {
              VoiceInputState.recording => Icons.stop_circle_outlined,
              VoiceInputState.transcribing => Icons.hourglass_top_rounded,
              _ => Icons.mic_none_rounded,
            },
            size: 22,
            color: recording ? AppTheme.angry : AppTheme.textSecondary),
      ),
    );
  }
}
