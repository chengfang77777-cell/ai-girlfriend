import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme.dart';
import 'character_portrait.dart';
import 'press_scale.dart';
import 'confirm_dialog.dart';

class PersonalityTag {
  final String label;

  const PersonalityTag({required this.label});
}

/// A responsive character tile. Its parent owns its width and selection.
class CharacterCard extends StatefulWidget {
  final String name;

  /// 名字下面那行的备注（预设角色的“温柔学姐”）；没有就不显示
  final String? role;
  final int age;
  final List<PersonalityTag> personalityTags;

  /// 她用的模型（决定头像），见 [CharacterPortrait.modelOf]
  final String? model;

  /// 最近聊过的一句话；没聊过时为 null
  final String? lastLine;
  final bool isSelected;
  final VoidCallback? onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onClearChat;

  const CharacterCard({
    super.key,
    required this.name,
    this.role,
    required this.age,
    required this.personalityTags,
    this.model,
    this.lastLine,
    this.isSelected = false,
    this.onTap,
    this.onEdit,
    this.onDelete,
    this.onClearChat,
  });

  bool get isPreset => onEdit == null && onDelete == null;

  @override
  State<CharacterCard> createState() => _CharacterCardState();
}

class _CharacterCardState extends State<CharacterCard> {
  bool _hover = false;

  bool get _hasMenu =>
      widget.onEdit != null ||
      widget.onDelete != null ||
      widget.onClearChat != null;

  Future<void> _confirmClear() async {
    if (await confirmAction(context,
        title: '清除聊天记录',
        message: '确定要清除与「${widget.name}」的全部聊天记录吗？\n清除前会自动备份，可在「设置 - 数据」中恢复。',
        confirmLabel: '清除',
        danger: true)) {
      widget.onClearChat?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.isSelected;
    return Semantics(
      selected: selected,
      button: widget.onTap != null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        transform: Matrix4.translationValues(0, _hover ? -3 : 0, 0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
                color: AppTheme.shadow
                    .withOpacity(_hover ? (AppTheme.isDark ? .5 : .14) : 0),
                blurRadius: 26,
                offset: const Offset(0, 12)),
          ],
        ),
        child: PressScale(
          pressed: .97,
          enabled: widget.onTap != null,
          child: Material(
          color: AppTheme.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(
                width: selected ? 2 : 1,
                color: selected ? AppTheme.accentPink : AppTheme.cardBorder),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onHover: (value) => setState(() => _hover = value),
            onTap: widget.onTap == null
                ? null
                : () {
                    HapticFeedback.lightImpact();
                    widget.onTap!();
                  },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 1.22,
                  child: Stack(fit: StackFit.expand, children: [
                    AnimatedScale(
                      scale: _hover ? 1.035 : 1,
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      child: CharacterPortrait(
                          model: widget.model,
                          fallback: widget.name,
                          radius: 0),
                    ),
                    if (selected)
                      const Positioned(left: 12, top: 12, child: _NowBadge()),
                    if (_hasMenu)
                      Positioned(right: 8, top: 8, child: _buildActionMenu()),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Flexible(
                                child: Text(widget.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge)),
                            const SizedBox(width: 8),
                            Text('${widget.age} 岁',
                                style: Theme.of(context).textTheme.bodySmall),
                          ]),
                      Text(widget.role ?? (widget.isPreset ? '预设角色' : '自定义角色'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall),
                      const SizedBox(height: 10),
                      // 固定一行：各张卡片一样高，排起来才整齐
                      Text(
                          widget.personalityTags
                              .map((tag) => tag.label)
                              .join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12.5,
                              height: 1.4,
                              color: AppTheme.textPrimary)),
                      const SizedBox(height: 6),
                      Text(widget.lastLine ?? '暂无对话',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12.5,
                              height: 1.4,
                              color: AppTheme.textSecondary)),
                    ],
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

  Widget _buildActionMenu() {
    return Material(
      color: const Color(0x66000000),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: PopupMenuButton<String>(
        tooltip: '角色选项',
        icon: const Icon(Icons.more_horiz, color: Colors.white, size: 18),
        constraints: const BoxConstraints(minWidth: 140),
        style: const ButtonStyle(
            visualDensity: VisualDensity.compact,
            minimumSize: WidgetStatePropertyAll(Size(34, 34)),
            padding: WidgetStatePropertyAll(EdgeInsets.zero)),
        onSelected: (value) {
          if (value == 'edit') widget.onEdit?.call();
          if (value == 'clear') _confirmClear();
          // The character list owns deletion and its confirmation dialog.
          if (value == 'delete') widget.onDelete?.call();
        },
        itemBuilder: (_) => [
          if (widget.onEdit != null)
            const PopupMenuItem(value: 'edit', child: Text('编辑角色')),
          if (widget.onClearChat != null)
            const PopupMenuItem(value: 'clear', child: Text('清除聊天记录')),
          if (widget.onDelete != null)
            PopupMenuItem(
                value: 'delete',
                child: Text('删除角色', style: TextStyle(color: AppTheme.angry))),
        ],
      ),
    );
  }
}

/// 头像左上角的“当前角色”
class _NowBadge extends StatelessWidget {
  const _NowBadge();

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
            color: const Color(0xFFE8627F),
            borderRadius: BorderRadius.circular(12)),
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.favorite_rounded, size: 11, color: Colors.white),
            SizedBox(width: 5),
            Text('当前角色',
                style: TextStyle(
                    fontSize: 11.5,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: Colors.white)),
          ]),
        ),
      );
}
