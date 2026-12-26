import 'dart:io';

// Gradle runs this entry point directly, including before Dart package resolution.
// ignore: avoid_relative_lib_imports
import '../lib/src/concord_patch.dart';

void main(List<String> args) {
  if (args.length != 2) {
    throw ArgumentError('Expected app root and Concord path');
  }
  prepareConcord(root: Directory(args[0]), workspace: Directory(args[1]));
}
