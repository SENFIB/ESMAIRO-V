import 'package:flutter/material.dart';
import 'package:esmairo_v/app/localization.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';
import 'package:provider/provider.dart';

class SectionCard extends StatelessWidget {
  final String? title;
  final List<Widget> children;
  final EdgeInsets padding;
  final Widget? trailing;

  const SectionCard({
    super.key,
    this.title,
    required this.children,
    this.padding = const EdgeInsets.all(16),
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null)
              Row(
                children: [
                  Expanded(
                    child: AppText(title!,
                        style: theme.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600)),
                  ),
                  if (trailing != null) trailing!,
                ],
              ),
            if (title != null) const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

class SettingsSwitch extends StatelessWidget {
  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const SettingsSwitch({
    super.key,
    required this.label,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppText(label, style: const TextStyle(fontWeight: FontWeight.w500)),
              if (subtitle != null)
                AppText(subtitle!, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
        Switch(value: value, onChanged: onChanged),
      ],
    );
  }
}

class Pill extends StatelessWidget {
  final String label;
  final Color color;
  final Color? textColor;
  const Pill({super.key, required this.label, required this.color, this.textColor});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(999),
      ),
      child: AppText(label,
          style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: textColor ?? Colors.white)),
    );
  }
}

/// Language selector intended for the main AppBar on every destination. It
/// changes the MaterialApp locale immediately and SettingsStore persists it.
class LanguageSelector extends StatelessWidget {
  const LanguageSelector({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsStore>();
    final localizations = AppLocalizations.of(context);
    return PopupMenuButton<String>(
      key: const ValueKey('language-selector'),
      tooltip: localizations.translate('language'),
      icon: const Icon(Icons.language_rounded),
      onSelected: (value) {
        settings.setLanguage(value);
      },
      itemBuilder: (context) => const [
        PopupMenuItem(value: 'en', child: AppText('english')),
        PopupMenuItem(value: 'fa', child: AppText('persian')),
        PopupMenuItem(value: 'ar', child: AppText('arabic')),
      ],
    );
  }
}

class EmptyHint extends StatelessWidget {
  final String message;
  const EmptyHint(this.message, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: AppText(message,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: Theme.of(context).hintColor)),
        ),
      );
}
