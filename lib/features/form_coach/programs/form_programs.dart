import '../../exercises/exercise.dart';
import '../engine/form_program.dart';
import 'chest_back.dart';
import 'core_cardio.dart';
import 'legs.dart';
import 'shoulders_arms.dart';

/// Form-check rules for every bundled exercise.
final List<FormProgram> allFormPrograms = [
  ...chestBackPrograms,
  ...legPrograms,
  ...shoulderArmPrograms,
  ...coreCardioPrograms,
];

final Map<String, FormProgram> _byName = {for (final p in allFormPrograms) p.exercise.toLowerCase(): p};

/// The form coach for [exercise], or null when there is none. Custom
/// exercises have no coach: the app can't know how they should look.
FormProgram? formProgramFor(Exercise exercise) =>
    exercise.isCustom ? null : _byName[exercise.name.trim().toLowerCase()];
