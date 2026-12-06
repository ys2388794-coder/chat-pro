import 'package:material_ui/material_ui.dart';

/// Single source of truth for motion in Chat Pro.
///
/// Each entry names the principle from the 19 it serves, so a constant is
/// never tuned by feel. Anything not listed here should not animate.
class MotionSpec {
  const MotionSpec._();

  // ---------------------------------------------------------------- frequency
  //
  // Frequency of use: sending a message happens ~50 times a day, so the send
  // path has no animation at all. Same for switching tabs by keyboard.
  static const Duration send = Duration.zero;
  static const Duration frequentAction = Duration.zero;

  // ------------------------------------------------------------------- melt
  //
  // Rubber banding + slow in slow out + Doherty: nothing real starts or stops
  // instantly, and the middle of the move is the fast part.
  static const Duration melt = Duration(milliseconds: 240);
  static const Curve meltCurve = Curves.easeInOutCubicEmphasized;

  // ---------------------------------------------------------- anticipation
  //
  // Anticipation: wind up before the move. The bar lifts 2 px, then drops into
  // the pill. Short enough to read as intent, not as a separate step.
  static const Duration anticipation = Duration(milliseconds: 90);
  static const double anticipationLift = 2;

  // ------------------------------------------------------------------- peak
  //
  // Peak-end rule: people judge an experience by its peak and how it ended.
  // In chat that is the moment after send, so the confirmation gets the one
  // generous beat in the app. The send button itself still does not animate.
  static const Duration peakIn = Duration(milliseconds: 160);
  static const Duration peakHold = Duration(milliseconds: 700);
  static const Duration peakOut = Duration(milliseconds: 220);
  static const Curve peakCurve = Curves.easeOutCubic;

  // ---------------------------------------------------------------- stagger
  //
  // Staggering + anticipation: the second surface answers one beat later so
  // the eye reads what is about to happen before it happens.
  static const Duration staggerStep = Duration(milliseconds: 60);
  static Duration staggered(int index, Duration base) =>
      base + staggerStep * index;

  // --------------------------------------------------------------- selection
  //
  // Follow through + squash and stretch + origin awareness: the selection
  // grows out of the item you tapped, overshoots a little, settles.
  static const Duration select = Duration(milliseconds: 320);
  static const Curve selectCurve = Curves.easeOutBack;
  static const double selectStartScale = 0.86;

  // ------------------------------------------------------------------ arcs
  //
  // Arcs: travel follows a curve, not a straight line. A highlight that moves
  // between destinations bows toward the edge it travels along.
  static const double arcBow = 0.08;

  // ------------------------------------------------------------ interruptible
  //
  // Interruptible motion: every animation here is implicit or retargetable, so
  // a second tap mid-flight reverses it instead of queueing behind it.
  static const bool interruptible = true;

  // ------------------------------------------------------------- hick / fitts
  //
  // Hick's law says fewer destinations are faster to choose. The owner's own
  // list asks for five (Chats, Groups, Calls, Search, Profile), so five is the
  // ceiling here and nothing may add a sixth without removing one.
  static const int maxDestinations = 5;

  /// Fitts's law + Von Restorff: the primary action is the only filled
  /// control, and every target is at least this big.
  static const double minTouchTarget = 44;

  // ------------------------------------------------------------- secondary
  //
  // Secondary action: the press ripple is the only supporting motion, and it
  // never competes with the melt or the selection.
  static const double rippleOpacity = 0.12;

  // ------------------------------------------------------------ solid drawing
  //
  // Solid drawing: one weight and one volume across the surfaces. The glass
  // keeps a single bevel and a single corner radius per shape, so a moving
  // surface never changes volume.
  static const double consistentRadius = 28;
}
