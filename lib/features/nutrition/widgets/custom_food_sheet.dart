import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart'
    show customFoodEditWithdrawsReview;
import '../providers/nutrition_provider.dart';

/// Bottom sheet to add a custom food, or (with [existing]) to view and edit
/// one. [existing] is a row as `FoodRepository.getCustomFoods()` returns it.
/// Saves through `NutritionWriteService.upsertCustomFood` (customBox, then a
/// background sync to Supabase).
void showCustomFoodSheet(BuildContext context,
    {Map<String, dynamic>? existing}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _CustomFoodSheet(existing: existing),
  );
}

/// The one validation of the sheet's numbers, shared by create and edit:
/// the message to show, or null when every value is in range.
String? customFoodValidationError({
  required double calories,
  required double protein,
  required double carbs,
  required double fat,
  required double fiber,
  required double servingG,
}) {
  if (calories < 0.1 || calories > 2000) {
    return 'Calories must be 0.1–2000 kcal per 100g';
  }
  if (protein < 0 || protein > 100) return 'Protein must be 0–100 g per 100g';
  if (carbs < 0 || carbs > 100) return 'Carbs must be 0–100 g per 100g';
  if (fat < 0 || fat > 100) return 'Fat must be 0–100 g per 100g';
  if (fiber < 0 || fiber > 50) return 'Fiber must be 0–50 g per 100g';
  if (servingG < 1 || servingG > 10000) {
    return 'Serving weight must be 1–10,000 g';
  }
  return null;
}

class _CustomFoodSheet extends ConsumerStatefulWidget {
  const _CustomFoodSheet({this.existing});

  /// The food being edited, or null to create one.
  final Map<String, dynamic>? existing;

  @override
  ConsumerState<_CustomFoodSheet> createState() => _CustomFoodSheetState();
}

class _CustomFoodSheetState extends ConsumerState<_CustomFoodSheet> {
  final _nameController = TextEditingController();
  final _caloriesController = TextEditingController();
  final _proteinController = TextEditingController();
  final _carbsController = TextEditingController();
  final _fatController = TextEditingController();
  final _fiberController = TextEditingController();
  final _servingDescController = TextEditingController(text: '1 serving');
  final _servingGController = TextEditingController(text: '100');

  bool _shareWithCommunity = false;
  String? _error;
  bool _saving = false;

  /// True from the tap on DELETE FOOD until the result (and while its confirm
  /// dialog is open): a second tap must not start a second delete.
  bool _deleting = false;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e == null) return;
    String shown(Object? v) {
      final d = v is num ? v.toDouble() : double.tryParse('$v');
      if (d == null) return '';
      return d == d.roundToDouble() ? d.toInt().toString() : d.toString();
    }

    _nameController.text = (e['name'] ?? '').toString();
    _caloriesController.text = shown(e['calories_per_100g']);
    _proteinController.text = shown(e['protein_per_100g']);
    _carbsController.text = shown(e['carbs_per_100g']);
    _fatController.text = shown(e['fat_per_100g']);
    _fiberController.text = shown(e['fiber_per_100g']);
    final desc = (e['standard_serving_desc'] ?? '').toString();
    _servingDescController.text = desc.isEmpty ? '1 serving' : desc;
    final sg = shown(e['standard_serving_g']);
    _servingGController.text = sg.isEmpty ? '100' : sg;
    _shareWithCommunity = e['submitted_to_db'] == true;
  }

  bool get _isValid =>
      _nameController.text.trim().isNotEmpty &&
      (double.tryParse(_caloriesController.text) ?? 0) > 0;

  @override
  void dispose() {
    _nameController.dispose();
    _caloriesController.dispose();
    _proteinController.dispose();
    _carbsController.dispose();
    _fatController.dispose();
    _fiberController.dispose();
    _servingDescController.dispose();
    _servingGController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      height: MediaQuery.of(context).size.height * 0.8,
      decoration: const BoxDecoration(
        color: AppColors.bg,
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.cardL)),
      ),
      child: Column(
        children: [
          // Drag handle
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 8),
            child: Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.textDisabled,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),

          // Title
          Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.screenPadding),
            child: Row(
              children: [
                Text(
                  _isEdit ? 'Edit Custom Food' : 'Add Custom Food',
                  style: AppTypography.body.copyWith(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.close,
                      color: AppColors.textSecondary, size: 22),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),

          // Form
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.screenPadding),
              children: [
                _buildField('Food Name *', _nameController,
                    hint: 'e.g. Homemade Dal Makhani'),
                const SizedBox(height: 12),

                Text(
                  'NUTRITION PER 100g',
                  style: AppTypography.monoXs.copyWith(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textDim, letterSpacing: 1.2),
                ),
                const SizedBox(height: 8),

                Row(
                  children: [
                    Expanded(
                        child: _buildNumberField(
                            'Calories *', _caloriesController, 'kcal')),
                    const SizedBox(width: 8),
                    Expanded(
                        child: _buildNumberField(
                            'Protein', _proteinController, 'g')),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                        child: _buildNumberField(
                            'Carbs', _carbsController, 'g')),
                    const SizedBox(width: 8),
                    Expanded(
                        child:
                            _buildNumberField('Fat', _fatController, 'g')),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                        child: _buildNumberField(
                            'Fiber', _fiberController, 'g')),
                    const SizedBox(width: 8),
                    const Expanded(child: SizedBox()),
                  ],
                ),

                const SizedBox(height: 16),

                Text(
                  'STANDARD SERVING',
                  style: AppTypography.monoXs.copyWith(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textDim, letterSpacing: 1.2),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                        child: _buildField(
                            'Description', _servingDescController,
                            hint: '1 bowl')),
                    const SizedBox(width: 8),
                    Expanded(
                        child: _buildNumberField(
                            'Weight', _servingGController, 'g')),
                  ],
                ),
              ],
            ),
          ),

          // Share with community toggle (hidden once the food is submitted:
          // an edit cannot withdraw it, only a content change does, below).
          if (!(_isEdit && widget.existing!['submitted_to_db'] == true))
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Share with AVYA community',
                      style: AppTypography.body
                          .copyWith(fontSize: 13, color: AppColors.textDim),
                    ),
                  ),
                  Switch(
                    value: _shareWithCommunity,
                    onChanged: (v) => setState(() => _shareWithCommunity = v),
                    activeThumbColor: AppColors.accent,
                    activeTrackColor: AppColors.accent.withValues(alpha: 0.3),
                  ),
                ],
              ),
            ),
          if (_isEdit && customFoodEditWithdrawsReview(widget.existing!))
            Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.screenPadding),
              child: Text(
                'Changing this food takes it out of the community review '
                'until you share it again. Votes already cast stay.',
                key: const Key('custom_food_review_notice'),
                style: AppTypography.bodySm
                    .copyWith(fontSize: 12, color: AppColors.warn),
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.screenPadding, vertical: 4),
              child: Text(
                _error!,
                key: const Key('custom_food_error'),
                style: AppTypography.bodySm
                    .copyWith(fontSize: 12, color: AppColors.red),
              ),
            ),
          const SizedBox(height: 4),

          // Delete (edit mode only; programme step 4b, OI-577).
          if (_isEdit && ref.read(customFoodProvider.notifier).canDeleteCustomFood)
            Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.screenPadding),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: const Key('custom_food_delete'),
                  onPressed: _saving || _deleting ? null : _confirmAndDelete,
                  child: Text(
                    'DELETE FOOD',
                    style: AppTypography.mono.copyWith(
                      color: AppColors.bad,
                      letterSpacing: 2,
                    ),
                  ),
                ),
              ),
            ),

          // Save button
          Padding(
            padding: EdgeInsets.fromLTRB(
                AppSpacing.screenPadding,
                8,
                AppSpacing.screenPadding,
                16 + bottomInset),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _isValid && !_saving && !_deleting ? _save : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  disabledBackgroundColor: AppColors.input,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                ),
                child: Text(
                  _isEdit ? 'Save changes' : 'Save Custom Food',
                  style: AppTypography.body.copyWith(fontWeight: FontWeight.w900, color: _isValid ? Colors.black : AppColors.textDim),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    final calories = double.tryParse(_caloriesController.text) ?? 0;
    final protein = double.tryParse(_proteinController.text) ?? 0;
    final carbs = double.tryParse(_carbsController.text) ?? 0;
    final fat = double.tryParse(_fatController.text) ?? 0;
    final fiber = double.tryParse(_fiberController.text) ?? 0;
    final servingG = double.tryParse(_servingGController.text) ?? 0;

    // Range validation — prevents nonsensical data from reaching Hive/Supabase.
    final problem = customFoodValidationError(
      calories: calories,
      protein: protein,
      carbs: carbs,
      fat: fat,
      fiber: fiber,
      servingG: servingG,
    );
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }

    final name = _nameController.text.trim();
    final desc = _servingDescController.text.trim().isEmpty
        ? null
        : _servingDescController.text.trim();
    final notifier = ref.read(customFoodProvider.notifier);
    setState(() {
      _saving = true;
      _error = null;
    });
    final result = _isEdit
        ? await notifier.editCustomFood(
            id: widget.existing!['id'].toString(),
            name: name,
            caloriesPer100g: calories,
            proteinPer100g: protein,
            carbsPer100g: carbs,
            fatPer100g: fat,
            fiberPer100g: fiber,
            servingDesc: desc,
            servingG: servingG,
            submittedToDb: _shareWithCommunity,
          )
        : await notifier.addCustomFood(
            name: name,
            caloriesPer100g: calories,
            proteinPer100g: protein,
            carbsPer100g: carbs,
            fatPer100g: fat,
            fiberPer100g: fiber,
            servingDesc: desc,
            servingG: servingG,
            submittedToDb: _shareWithCommunity,
          );
    if (!mounted) return;
    if (!result.success) {
      setState(() {
        _saving = false;
        _error = result.code == 'duplicate_name'
            ? 'You already have a food named "$name". Tap it in YOUR FOODS to edit it.'
            : result.errorMessage == 'not_found'
                ? 'This food is no longer in your list. Close this sheet and open it again.'
                : 'Could not save this food. Try again.';
      });
      return;
    }

    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _isEdit ? 'Saved "$name"' : 'Added "$name" to your foods',
          style: AppTypography.body.copyWith(fontSize: 13),
        ),
        backgroundColor: AppColors.card,
      ),
    );
  }

  /// Confirm, then delete through the notifier (the sheet never calls the
  /// service). One neutral copy for every food: the local `approved` flag is
  /// never written back from the cloud (4a), so the sheet cannot tell a shared
  /// food from an approved one.
  Future<void> _confirmAndDelete() async {
    if (_deleting || _saving) return;
    setState(() {
      _deleting = true;
      _error = null;
    });
    final name = (widget.existing!['name'] ?? '').toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.card)),
        title: Text('Delete this food?', style: AppTypography.h3),
        content: Text(
          'Delete "$name"? It is removed from your foods and, if you shared '
          'it, from the review queue. Votes already cast and any library copy '
          'stay. Meals you logged keep their numbers.',
          key: const Key('custom_food_delete_text'),
          style: AppTypography.body.copyWith(color: AppColors.textDim),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('CANCEL',
                style: AppTypography.mono.copyWith(
                  color: AppColors.textDim,
                  letterSpacing: 2,
                )),
          ),
          TextButton(
            key: const Key('custom_food_delete_confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('DELETE',
                style: AppTypography.mono.copyWith(
                  color: AppColors.bad,
                  letterSpacing: 2,
                )),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (confirmed != true) {
      setState(() => _deleting = false);
      return;
    }
    final result = await ref
        .read(customFoodProvider.notifier)
        .deleteCustomFood(widget.existing!['id'].toString());
    if (!mounted) return;
    if (!result.success) {
      setState(() {
        _deleting = false;
        _error = result.errorMessage == 'not_found'
            ? 'This food is no longer in your list. Close this sheet and open it again.'
            : 'Could not delete this food. Try again.';
      });
      return;
    }
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Deleted "$name"',
          style: AppTypography.body.copyWith(fontSize: 13),
        ),
        backgroundColor: AppColors.card,
      ),
    );
  }

  Widget _buildField(String label, TextEditingController controller,
      {String? hint}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.bodySm.copyWith(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textDim),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: AppColors.input,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border),
          ),
          child: TextField(
            controller: controller,
            onChanged: (_) => setState(() {}),
            style: AppTypography.body.copyWith(color: AppColors.textPrimary),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: AppTypography.body.copyWith(color: AppColors.textDisabled),
              border: InputBorder.none,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildNumberField(
      String label, TextEditingController controller, String suffix) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.bodySm.copyWith(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textDim),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: AppColors.input,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  onChanged: (_) => setState(() {}),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                        RegExp(r'^\d*\.?\d{0,1}')),
                  ],
                  style: AppTypography.body.copyWith(color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    hintText: '0',
                    hintStyle: AppTypography.body.copyWith(color: AppColors.textDisabled),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
              Text(
                suffix,
                style: AppTypography.bodySm.copyWith(color: AppColors.textDim),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
