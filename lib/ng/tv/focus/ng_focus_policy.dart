import 'package:flutter/widgets.dart';

/// Why primary focus arrived at a target node.
enum NgFocusCause { explicit, user, framework }

/// Classifies a primary-focus arrival from explicit request, forced-out previous node, and user input signals.
NgFocusCause classifyFocusArrival({
  required bool explicitRequest,
  required bool previousForcedOut,
  required bool userInputSinceLastArrival,
}) {
  if (explicitRequest) return NgFocusCause.explicit;
  if (previousForcedOut) return NgFocusCause.framework;
  if (userInputSinceLastArrival) return NgFocusCause.user;
  return NgFocusCause.framework;
}

/// Returns whether a focus arrival with [cause] should update remembered focus.
bool shouldRemember(NgFocusCause cause) => cause != NgFocusCause.framework;

/// Returns true when [node] is non-null and was forced out (unmounted or unable to take focus).
bool isForcedOut(FocusNode? node) {
  if (node == null) return false;
  final context = node.context;
  if (context == null || !context.mounted) return true;
  return !node.canRequestFocus;
}
