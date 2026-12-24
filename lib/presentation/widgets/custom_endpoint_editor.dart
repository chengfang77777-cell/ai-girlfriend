import 'package:flutter/material.dart';

import '../../data/llm_provider.dart';
import '../../data/storage_service.dart';

/// 自定义 OpenAI 兼容端点表单卡片内嵌编辑器（支持 Ollama / LM Studio / OpenRouter 等）。
class CustomEndpointEditor extends StatefulWidget {
  const CustomEndpointEditor({
    super.key,
    required this.forVision,
    required this.storage,
    required this.onSaved,
  });

  final bool forVision;
  final StorageService storage;
  final VoidCallback onSaved;

  @override
  State<CustomEndpointEditor> createState() => _CustomEndpointEditorState();
}

class _CustomEndpointEditorState extends State<CustomEndpointEditor> {
  late TextEditingController _baseUrlCtrl;
  late TextEditingController _modelCtrl;
  late bool _supportsVision;
  late bool _disableThinking;

  @override
  void initState() {
    super.initState();
    final cfg = CustomLlmConfig.load(widget.storage, forVision: widget.forVision);
    _baseUrlCtrl = TextEditingController(text: cfg.baseUrl);
    _modelCtrl = TextEditingController(text: cfg.model);
    _supportsVision = cfg.supportsVision;
    _disableThinking = cfg.disableThinking;
  }

  @override
  void dispose() {
    _baseUrlCtrl.dispose();
    _modelCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final cfg = CustomLlmConfig(
      name: widget.forVision ? '自定义识图（OpenAI / Ollama）' : '自定义（OpenAI / Ollama）',
      baseUrl: _baseUrlCtrl.text,
      model: _modelCtrl.text,
      supportsVision: widget.forVision ? true : _supportsVision,
      disableThinking: _disableThinking,
    );
    await cfg.save(widget.storage, forVision: widget.forVision);
    widget.onSaved();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        const SizedBox(height: 8),
        TextField(
          controller: _baseUrlCtrl,
          decoration: const InputDecoration(
            labelText: 'Base URL（含 /v1）',
            hintText: '如 http://127.0.0.1:11434/v1 或 https://openrouter.ai/api/v1',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _modelCtrl,
          decoration: const InputDecoration(
            labelText: '模型名 (Model)',
            hintText: '如 qwen2.5:7b / llama3.2 / openai/gpt-4o-mini',
          ),
        ),
        const SizedBox(height: 8),
        if (!widget.forVision)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('此模型支持看图 (Vision)'),
            value: _supportsVision,
            onChanged: (v) => setState(() => _supportsVision = v),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('关闭深度思考 (thinking: disabled)'),
          subtitle: const Text('适配部分默认开启推理的兼容端点'),
          value: _disableThinking,
          onChanged: (v) => setState(() => _disableThinking = v),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.tonal(
            onPressed: _save,
            child: const Text('保存端点配置'),
          ),
        ),
      ],
    );
  }
}
