import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../models/life_stage.dart';
import '../models/month_names.dart';
import '../models/person.dart';
import '../models/title_case.dart';
import '../providers/people_provider.dart';
import '../services/circle_mcp.dart';
import '../theme/design_tokens.dart';
import 'privacy_screen.dart';
import 'profile_screen.dart';

class FormScreen extends StatefulWidget {
  final Person? person;

  /// Makes the connection for one MCP republish. Each republish closes its
  /// own, so leaving this screen does not cut off one that is still running.
  final CircleMcpPublisher Function() createPublisher;

  const FormScreen({
    super.key,
    this.person,
    this.createPublisher = CircleMcpPublisher.new,
  });

  @override
  State<FormScreen> createState() => _FormScreenState();
}

class _FormScreenState extends State<FormScreen> {
  final _formKey = GlobalKey<FormState>();

  late LifeStage _stage;
  late TextEditingController _nameController;
  int? _bMonth;
  bool _birthdayExpanded = false;
  bool _hasDay = false;
  bool _ageEstimated = false;
  late TextEditingController _bDayController;
  late TextEditingController _bYearController;
  late TextEditingController _ageController;
  late TextEditingController _yearController;
  late TextEditingController _majorController;
  late TextEditingController _schoolController;
  late TextEditingController _gradeController;
  late TextEditingController _occupationController;
  late TextEditingController _locationController;
  late TextEditingController _interestsController;
  late TextEditingController _dietaryController;
  late TextEditingController _howKnowController;
  late TextEditingController _notesController;

  final months = monthNames;

  @override
  void initState() {
    super.initState();
    final p = widget.person;

    _stage = p?.stage ?? LifeStage.college;
    _nameController = TextEditingController(text: p?.name ?? '');
    _bMonth = p?.bMonth;
    _birthdayExpanded = p?.hasBirthday ?? false;
    _hasDay = p?.bDay != null;
    _ageEstimated = p?.isAgeEstimate ?? false;
    _bDayController = TextEditingController(text: p?.bDay?.toString() ?? '');
    _bYearController = TextEditingController(text: p?.bYear?.toString() ?? '');
    _ageController = TextEditingController();
    _yearController = TextEditingController(text: p?.year ?? '');
    _majorController = TextEditingController(text: p?.major ?? '');
    _schoolController = TextEditingController(text: p?.school ?? '');
    _gradeController = TextEditingController(text: p?.grade ?? '');
    _occupationController = TextEditingController(text: p?.occupation ?? '');
    _locationController = TextEditingController(text: p?.location ?? '');
    _interestsController = TextEditingController(
      text: (p?.interests ?? []).join(', '),
    );
    _dietaryController = TextEditingController(
      text: (p?.dietary ?? []).join(', '),
    );
    _howKnowController = TextEditingController(text: p?.howKnow ?? '');
    _notesController = TextEditingController(text: p?.notes ?? '');

    _nameController.addListener(_onNameChanged);
  }

  bool _agePrefilled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_agePrefilled) return;
    _agePrefilled = true;
    final p = widget.person;
    if (p != null && p.bMonth == null && p.bYear != null) {
      final age = p.getAge(
        referenceDate: Provider.of<PeopleProvider>(
          context,
          listen: false,
        ).today,
      );
      if (age != null) _ageController.text = age.toString();
    }
  }

  void _onNameChanged() {
    _applyTitleCase(_nameController);
    if (mounted) setState(() {});
  }

  /// Reformats [controller] to title case in place, keeping the caret where it
  /// was so live editing doesn't jump.
  void _applyTitleCase(TextEditingController controller) {
    final formatted = titleCase(controller.text);
    if (formatted == controller.text) return;
    final value = controller.value;
    final max = formatted.length;
    final selection = value.selection.isValid
        ? TextSelection(
            baseOffset: value.selection.baseOffset.clamp(0, max),
            extentOffset: value.selection.extentOffset.clamp(0, max),
          )
        : value.selection;
    controller.value = value.copyWith(
      text: formatted,
      selection: selection,
      composing: TextRange.empty,
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _bDayController.dispose();
    _bYearController.dispose();
    _ageController.dispose();
    _yearController.dispose();
    _majorController.dispose();
    _schoolController.dispose();
    _gradeController.dispose();
    _occupationController.dispose();
    _locationController.dispose();
    _interestsController.dispose();
    _dietaryController.dispose();
    _howKnowController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  String get _initials {
    final words = _nameController.text
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return '?';
    if (words.length == 1) return words[0][0].toUpperCase();
    return (words[0][0] + words[1][0]).toUpperCase();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final provider = Provider.of<PeopleProvider>(context, listen: false);

    final id = widget.person?.id ?? DateTime.now().millisecondsSinceEpoch;

    int? bMonth;
    int? bDay;
    int? bYear;
    if (_birthdayExpanded) {
      bMonth = _bMonth;
      bYear = int.tryParse(_bYearController.text.trim());
      bDay = _hasDay ? int.tryParse(_bDayController.text.trim()) : null;
    } else {
      final age = int.tryParse(_ageController.text.trim());
      if (age != null) {
        final today = Provider.of<PeopleProvider>(context, listen: false).today;
        bYear = today.year - age;
      }
    }

    final interests = _interestsController.text
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final dietary = _dietaryController.text
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final person = Person(
      id: id,
      name: titleCase(_nameController.text.trim()),
      stage: _stage,
      bMonth: bMonth,
      bDay: bDay,
      bYear: bYear,
      ageEstimated: !_birthdayExpanded && bYear != null && _ageEstimated,
      year: _yearController.text.trim(),
      major: _majorController.text.trim(),
      school: _schoolController.text.trim(),
      grade: _gradeController.text.trim(),
      occupation: _occupationController.text.trim(),
      location: _locationController.text.trim(),
      interests: interests,
      dietary: dietary,
      howKnow: _howKnowController.text.trim(),
      notes: _notesController.text.trim(),
    );

    try {
      await provider.savePerson(person);
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not save. Your circle was not changed.'),
        ),
      );
      return;
    }
    if (!mounted) return;
    _syncPublishedCopy(ScaffoldMessenger.of(context), provider);
    if (widget.person == null) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => ProfileScreen(person: person)),
      );
    } else {
      Navigator.pop(context);
    }
  }

  /// Updates the published MCP snapshot after a local change, when MCP sync
  /// is set up. A failure leaves the local change in place and says how to
  /// retry.
  void _syncPublishedCopy(
    ScaffoldMessengerState messenger,
    PeopleProvider provider,
  ) {
    final people = List<Person>.from(provider.people);
    final createPublisher = widget.createPublisher;
    unawaited(() async {
      try {
        await republishPublishedSnapshot(
          people,
          createPublisher: createPublisher,
        );
      } on Object {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Your circle changed on this device, but Circle could not update '
              'your published MCP copy. Tap Publish now under Settings → AI '
              'apps (MCP) to try again.',
            ),
          ),
        );
      }
    }());
  }

  void _delete() {
    if (widget.person == null) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Person'),
        content: Text(
          'Are you sure you want to delete ${widget.person!.name}? This '
          'removes them from this device. If MCP publishing is set up and you '
          'have published a snapshot, Circle also updates your published '
          'cloud copy.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () async {
              final provider = Provider.of<PeopleProvider>(
                context,
                listen: false,
              );
              final messenger = ScaffoldMessenger.of(context);
              Navigator.pop(ctx); // Close dialog
              try {
                await provider.deletePerson(widget.person!.id);
              } on Object {
                messenger.showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Could not delete. Your circle was not changed.',
                    ),
                  ),
                );
                return;
              }
              if (!mounted) return;
              _syncPublishedCopy(messenger, provider);
              // Pop any profile/form routes above the shell so the deleted
              // person's profile is not left on the navigation stack.
              Navigator.popUntil(context, (route) => route.isFirst);
            },
            child: Text(
              'Delete',
              style: GoogleFonts.nunito(color: ctx.tokens.danger),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final isEditing = widget.person != null;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _header(tokens, isEditing),
            Expanded(
              child: Form(
                key: _formKey,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(22, 4, 22, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!isEditing) ...[
                        _privacyNotice(tokens),
                        const SizedBox(height: 18),
                      ],
                      Center(child: _avatarPreview(tokens)),
                      const SizedBox(height: 22),
                      _microLabel(tokens, 'Name'),
                      const SizedBox(height: 8),
                      _nameField(tokens),
                      const SizedBox(height: 18),
                      _microLabel(tokens, 'Life stage'),
                      const SizedBox(height: 8),
                      _stageSelector(tokens),
                      const SizedBox(height: 18),
                      _microLabel(tokens, 'Birthday'),
                      const SizedBox(height: 8),
                      if (_birthdayExpanded)
                        _birthdayEditor(tokens)
                      else
                        ..._ageOrBirthday(tokens),
                      const SizedBox(height: 18),
                      ..._stageSpecificFields(tokens),
                      const SizedBox(height: 18),
                      _microLabel(tokens, 'Location'),
                      const SizedBox(height: 8),
                      _field(
                        key: const Key('field-location'),
                        controller: _locationController,
                        hint: 'City',
                      ),
                      const SizedBox(height: 18),
                      _microLabel(
                        tokens,
                        'Interests',
                        suffix: '· comma-separated',
                      ),
                      const SizedBox(height: 8),
                      _field(
                        key: const Key('field-interests'),
                        controller: _interestsController,
                        hint: 'e.g. Hiking, Piano, Anime',
                      ),
                      const SizedBox(height: 18),
                      _microLabel(
                        tokens,
                        'Dietary',
                        suffix: '· comma-separated',
                      ),
                      const SizedBox(height: 8),
                      _field(
                        key: const Key('field-dietary'),
                        controller: _dietaryController,
                        hint: 'e.g. Vegetarian, No nuts',
                      ),
                      const SizedBox(height: 18),
                      _microLabel(tokens, 'How I know them'),
                      const SizedBox(height: 8),
                      _field(
                        key: const Key('field-howknow'),
                        controller: _howKnowController,
                        hint: 'e.g. College friend',
                      ),
                      const SizedBox(height: 18),
                      _microLabel(tokens, 'Notes & preferences'),
                      const SizedBox(height: 8),
                      _field(
                        key: const Key('field-notes'),
                        controller: _notesController,
                        hint: 'Anything you want to remember',
                        maxLines: 3,
                      ),
                      const SizedBox(height: 28),
                      if (isEditing) _deleteButton(tokens),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _privacyNotice(DesignTokens tokens) {
    return Material(
      color: tokens.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: const Key('form-privacy-notice'),
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const PrivacyScreen())),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: tokens.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Circle stores what you enter here on this device. '
                  'Notice at Collection',
                  style: GoogleFonts.nunito(
                    fontSize: 12.5,
                    height: 1.4,
                    fontWeight: FontWeight.w700,
                    color: tokens.muted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, size: 20, color: tokens.muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(DesignTokens tokens, bool isEditing) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 12, 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // On compact widths or enlarged text the action labels dominate the
          // row and starve the title into a one-character column. Stacking the
          // actions above a full-width title keeps both readable.
          final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
          final stacked = constraints.maxWidth < 360 || textScale > 1.25;

          final cancel = InkWell(
            key: const Key('form-cancel'),
            onTap: () => Navigator.pop(context),
            borderRadius: BorderRadius.circular(999),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    'Cancel',
                    style: GoogleFonts.nunito(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: tokens.muted,
                    ),
                  ),
                ),
              ),
            ),
          );

          final save = InkWell(
            key: const Key('form-save'),
            onTap: _save,
            borderRadius: BorderRadius.circular(999),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    'Save',
                    style: GoogleFonts.nunito(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      // Deep accent keeps the label above the 4.5:1 contrast
                      // floor on the cream chrome; plain accent is only ~2.7:1.
                      color: tokens.accentDeep,
                    ),
                  ),
                ),
              ),
            ),
          );

          final title = Text(
            isEditing ? 'Edit person' : 'Add person',
            textAlign: TextAlign.center,
            style: GoogleFonts.nunito(
              fontSize: 16,
              fontWeight: FontWeight.w900,
              color: tokens.text,
            ),
          );

          if (!stacked) {
            return Row(
              children: [
                cancel,
                Expanded(child: title),
                save,
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [cancel, save],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: title,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _avatarPreview(DesignTokens tokens) {
    return CircleAvatar(
      key: const Key('form-avatar'),
      radius: 38,
      backgroundColor: _stage.avatarBg,
      child: Text(
        _initials,
        style: GoogleFonts.nunito(
          color: _stage.avatarColor,
          fontWeight: FontWeight.w900,
          fontSize: 26,
        ),
      ),
    );
  }

  Widget _microLabel(DesignTokens tokens, String label, {String? suffix}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Flexible(
          child: Text(
            label.toUpperCase(),
            style: GoogleFonts.nunito(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
              color: tokens.faint,
            ),
          ),
        ),
        if (suffix != null)
          Flexible(
            child: Text(
              ' $suffix',
              style: GoogleFonts.nunito(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: tokens.faint2,
              ),
            ),
          ),
      ],
    );
  }

  Widget _field({
    required Key key,
    required TextEditingController controller,
    required String hint,
    TextInputType? keyboardType,
    int maxLines = 1,
    FormFieldValidator<String>? validator,
  }) {
    final tokens = context.tokens;
    return TextFormField(
      key: key,
      controller: controller,
      keyboardType: keyboardType,
      maxLines: maxLines,
      validator: validator,
      style: GoogleFonts.nunito(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: tokens.text,
      ),
      decoration: InputDecoration(
        hintText: hint,
        filled: true,
        fillColor: tokens.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        hintStyle: GoogleFonts.nunito(
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
          color: tokens.faint2,
        ),
        errorStyle: GoogleFonts.nunito(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: tokens.danger,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: tokens.inputBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: tokens.inputBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: tokens.accentDeep),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: tokens.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: tokens.danger),
        ),
      ),
    );
  }

  Widget _nameField(DesignTokens tokens) {
    return TextFormField(
      key: const Key('field-name'),
      controller: _nameController,
      validator: (val) =>
          val == null || val.trim().isEmpty ? 'Name is required' : null,
      style: GoogleFonts.nunito(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: tokens.text,
      ),
      decoration: InputDecoration(
        hintText: 'Full name',
        filled: true,
        fillColor: tokens.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        hintStyle: GoogleFonts.nunito(
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
          color: tokens.faint2,
        ),
        errorStyle: GoogleFonts.nunito(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: tokens.danger,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: tokens.inputBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: tokens.inputBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: tokens.accentDeep),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: tokens.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: tokens.danger),
        ),
      ),
    );
  }

  Widget _stageSelector(DesignTokens tokens) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final stages = LifeStage.values;
        const gap = 6.0;
        final perPill =
            (constraints.maxWidth - gap * (stages.length - 1)) / stages.length;
        final textScale = MediaQuery.textScalerOf(context).scale(12) / 12;
        // Under ~92px a stage label like "College" wraps to a second line.
        // Switch to a clean 2x2 grid there (and whenever text is enlarged).
        final useGrid = perPill < 92 || textScale > 1.15;

        if (!useGrid) {
          return Row(
            children: [
              for (var i = 0; i < stages.length; i++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: i == stages.length - 1 ? 0 : gap,
                    ),
                    child: _stagePill(tokens, stages[i]),
                  ),
                ),
            ],
          );
        }

        return Column(
          children: [
            Row(
              children: [
                Expanded(child: _stagePill(tokens, stages[0])),
                const SizedBox(width: 8),
                Expanded(child: _stagePill(tokens, stages[1])),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: _stagePill(tokens, stages[2])),
                const SizedBox(width: 8),
                Expanded(child: _stagePill(tokens, stages[3])),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _stagePill(DesignTokens tokens, LifeStage stage) {
    final isActive = _stage == stage;
    final brightness = Theme.of(context).brightness;
    return InkWell(
      key: Key('stage-segment-${stage.serialized}'),
      onTap: () => setState(() => _stage = stage),
      borderRadius: BorderRadius.circular(11),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        constraints: const BoxConstraints(minHeight: 48),
        decoration: BoxDecoration(
          // A tinted fill with the stage's dark text keeps every
          // selected segment above 4.5:1; white on the saturated
          // avatar colour tops out near 4.4:1 (college). Dark mode
          // pairs the translucent tint with light stage text.
          color: isActive ? stage.pillBg(brightness) : tokens.surface,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: isActive ? stage.avatarBg : tokens.chipBorder,
          ),
        ),
        child: Center(
          child: Text(
            stage.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.nunito(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: isActive
                  ? (brightness == Brightness.dark
                        ? stage.pillText(brightness)
                        : stage.avatarColor)
                  : tokens.chipText,
            ),
          ),
        ),
      ),
    );
  }

  Widget _addBirthdayButton(DesignTokens tokens) {
    return Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton.icon(
        key: const Key('add-birthday'),
        onPressed: () => setState(() => _birthdayExpanded = true),
        icon: const Icon(Icons.add, size: 18),
        label: const Text('Add birthday'),
        style: OutlinedButton.styleFrom(
          // Deep accent clears the 4.5:1 floor that plain accent misses.
          foregroundColor: tokens.accentDeep,
          textStyle: GoogleFonts.nunito(
            fontSize: 14,
            fontWeight: FontWeight.w800,
          ),
          side: BorderSide(color: tokens.chipBorder),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
          ),
        ),
      ),
    );
  }

  void _removeBirthday() {
    setState(() {
      _birthdayExpanded = false;
      _bMonth = null;
      _hasDay = false;
      _bDayController.clear();
      _bYearController.clear();
    });
  }

  Widget _birthdayEditor(DesignTokens tokens) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 14, child: _birthdayMonthField(tokens)),
            const SizedBox(width: 8),
            Expanded(
              flex: 12,
              child: _field(
                key: const Key('field-birthday-year'),
                controller: _bYearController,
                hint: 'Year',
                keyboardType: TextInputType.number,
                validator: _validateYear,
              ),
            ),
            IconButton(
              key: const Key('remove-birthday'),
              onPressed: _removeBirthday,
              tooltip: 'Remove birthday',
              icon: Icon(Icons.close, size: 20, color: tokens.muted),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Row(
          children: [
            Checkbox(
              key: const Key('add-day-checkbox'),
              value: _hasDay,
              visualDensity: VisualDensity.compact,
              onChanged: (value) => setState(() {
                _hasDay = value ?? false;
                if (!_hasDay) _bDayController.clear();
              }),
            ),
            Text(
              'Add day',
              style: GoogleFonts.nunito(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: tokens.muted,
              ),
            ),
          ],
        ),
        if (_hasDay) ...[
          const SizedBox(height: 8),
          _field(
            key: const Key('field-birthday-day'),
            controller: _bDayController,
            hint: 'Day',
            keyboardType: TextInputType.number,
            validator: _validateDay,
          ),
        ],
      ],
    );
  }

  Widget _birthdayMonthField(DesignTokens tokens) {
    return DropdownButtonFormField<int>(
      key: const Key('field-birthday-month'),
      initialValue: _bMonth,
      hint: Text(
        'Month',
        style: GoogleFonts.nunito(
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
          color: tokens.faint2,
        ),
      ),
      items: List.generate(12, (index) {
        return DropdownMenuItem(value: index + 1, child: Text(months[index]));
      }),
      onChanged: (val) {
        if (val != null) setState(() => _bMonth = val);
      },
      validator: (val) => val == null ? 'Month is required' : null,
      style: GoogleFonts.nunito(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: tokens.text,
      ),
      dropdownColor: tokens.surface,
      decoration: InputDecoration(
        filled: true,
        fillColor: tokens.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        errorStyle: GoogleFonts.nunito(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: tokens.danger,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: tokens.inputBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: tokens.inputBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: tokens.accentDeep),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: tokens.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: tokens.danger),
        ),
      ),
    );
  }

  String? _validateDay(String? val) {
    final text = val?.trim() ?? '';
    if (text.isEmpty) return 'Day is required';
    final day = int.tryParse(text);
    if (day == null) return 'Day must be a number';
    final month = _bMonth;
    final yearText = _bYearController.text.trim();
    final year = yearText.isEmpty ? null : int.tryParse(yearText);
    final maxDay = month == null ? 31 : _daysInMonth(month, year);
    if (day < 1 || day > maxDay) {
      return 'Invalid day for this month';
    }
    return null;
  }

  String? _validateYear(String? val) {
    final text = val?.trim() ?? '';
    if (text.isEmpty) return 'Year is required';
    final year = int.tryParse(text);
    if (year == null) return 'Year must be a number';
    final today = Provider.of<PeopleProvider>(context, listen: false).today;
    if (year > today.year) return 'Year can\'t be in the future';
    return null;
  }

  static int _daysInMonth(int month, int? year) {
    if (month == 2) {
      // Without a year, allow Feb 29 (the person may be a leap-day baby).
      if (year == null) return 29;
      return _isLeapYear(year) ? 29 : 28;
    }
    const days = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    return days[month - 1];
  }

  static bool _isLeapYear(int year) =>
      (year % 4 == 0 && year % 100 != 0) || year % 400 == 0;

  List<Widget> _ageOrBirthday(DesignTokens tokens) {
    return [
      _addBirthdayButton(tokens),
      const SizedBox(height: 14),
      _microLabel(tokens, 'Years old'),
      const SizedBox(height: 8),
      _field(
        key: const Key('field-age'),
        controller: _ageController,
        hint: 'Age in years',
        keyboardType: TextInputType.number,
        validator: _validateAge,
      ),
      const SizedBox(height: 2),
      Row(
        children: [
          Checkbox(
            key: const Key('age-estimate-checkbox'),
            value: _ageEstimated,
            onChanged: (value) =>
                setState(() => _ageEstimated = value ?? false),
          ),
          Text(
            'Estimate',
            style: GoogleFonts.nunito(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: tokens.muted,
            ),
          ),
        ],
      ),
    ];
  }

  String? _validateAge(String? val) {
    final text = val?.trim() ?? '';
    if (text.isEmpty) return null;
    final age = int.tryParse(text);
    if (age == null) return 'Age must be a number';
    if (age < 0 || age > 150) return 'Enter an age from 0 to 150';
    return null;
  }

  List<Widget> _stageSpecificFields(DesignTokens tokens) {
    switch (_stage) {
      case LifeStage.college:
        return [
          _microLabel(tokens, 'Year in school'),
          const SizedBox(height: 8),
          _field(
            key: const Key('field-year'),
            controller: _yearController,
            hint: 'e.g. Junior',
          ),
          const SizedBox(height: 14),
          _microLabel(tokens, 'Major'),
          const SizedBox(height: 8),
          _field(
            key: const Key('field-major'),
            controller: _majorController,
            hint: 'e.g. Psychology',
          ),
          const SizedBox(height: 14),
          _microLabel(tokens, 'College'),
          const SizedBox(height: 8),
          _field(
            key: const Key('field-college'),
            controller: _schoolController,
            hint: 'e.g. UCLA',
          ),
        ];
      case LifeStage.teens:
      case LifeStage.kids:
        return [
          _microLabel(tokens, 'Grade'),
          const SizedBox(height: 8),
          _field(
            key: const Key('field-grade'),
            controller: _gradeController,
            hint: 'e.g. 10th grade',
          ),
          const SizedBox(height: 14),
          _microLabel(tokens, 'School'),
          const SizedBox(height: 8),
          _field(
            key: const Key('field-school'),
            controller: _schoolController,
            hint: 'e.g. Lincoln HS',
          ),
        ];
      case LifeStage.adult:
        return [
          _microLabel(tokens, 'Occupation'),
          const SizedBox(height: 8),
          _field(
            key: const Key('field-occupation'),
            controller: _occupationController,
            hint: 'e.g. Nurse',
          ),
        ];
    }
  }

  Widget _deleteButton(DesignTokens tokens) {
    return Align(
      alignment: Alignment.center,
      child: InkWell(
        key: const Key('delete-person'),
        onTap: _delete,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Text(
            'Delete person',
            style: GoogleFonts.nunito(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: tokens.danger,
            ),
          ),
        ),
      ),
    );
  }
}
