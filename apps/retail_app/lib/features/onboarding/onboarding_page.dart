import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme/tokens.dart';
import '../../core/database/app_database.dart';
import '../../shared/widgets/app_widgets.dart';

/// First-run store setup. Saves to the local database; nothing leaves the
/// device. GSTIN is optional and is flagged as needing verification by a
/// qualified tax professional before live GST invoicing.
class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _gstin = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _phone.dispose();
    _gstin.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final db = ref.read(databaseProvider);
    final store = await db.getStore();
    if (store != null) {
      await (db.update(db.stores)..where((s) => s.id.equals(store.id))).write(
        StoresCompanion(
          name: Value(_name.text.trim()),
          address: Value(_address.text.trim()),
          phone: Value(_phone.text.trim()),
          gstin: Value(_gstin.text.trim().isEmpty ? null : _gstin.text.trim()),
        ),
      );
    }
    await db.setSetting('store_setup_done', '1');
    await db.recordAudit(
      action: 'store_setup',
      entityType: 'store',
      entityId: store?.id,
    );
    if (mounted) {
      setState(() => _saving = false);
      ref.invalidate(dashboardMetricsProvider);
      context.go('/dashboard');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Set up your store')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadii.lg),
                      child: Image.asset(
                        'assets/icons/app_icon.png',
                        width: 72,
                        height: 72,
                        semanticLabel: 'Roventis Retail logo',
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  const Text(
                    'Welcome to ROVENTIS RETAIL',
                    style: AppText.h1,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  const Text(
                    'Tell us about your shop. Everything is stored only on '
                    'this device — nothing is uploaded.',
                    style: AppText.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  AppTextField(
                    controller: _name,
                    label: 'Store name *',
                    hint: 'e.g. Roventis Demo Store',
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Store name is required'
                        : null,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  AppTextField(
                    controller: _address,
                    label: 'Address',
                    maxLines: 2,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  AppTextField(
                    controller: _phone,
                    label: 'Phone',
                    keyboardType: TextInputType.phone,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  AppTextField(
                    controller: _gstin,
                    label: 'GSTIN (optional)',
                    hint: '15-character GSTIN, e.g. 29ABCDE1234F1Z5',
                    validator: (v) {
                      final t = v?.trim() ?? '';
                      if (t.isEmpty) return null;
                      if (t.length != 15) {
                        return 'GSTIN must be 15 characters';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  const Text(
                    'GST settings must be verified by a qualified Indian tax '
                    'professional before live GST invoicing.',
                    style: AppText.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  AppButton(
                    label: 'Save and continue',
                    onPressed: _save,
                    isLoading: _saving,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  AppButton(
                    label: 'Skip for now (demo store)',
                    kind: AppButtonKind.secondary,
                    onPressed: () => context.go('/dashboard'),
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
