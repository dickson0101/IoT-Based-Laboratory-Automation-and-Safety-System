import 'package:flutter/material.dart';

import 'lab_models.dart';

/// What went wrong, grouped by where in the cycle it happened.
///
/// These mirror the failure branches in the system's decision flow: a sensor
/// that would not read, a command the controller refused, a notification that
/// did not arrive, and a period the cloud was unreachable. Each is recorded so
/// somebody can answer "why did the room do that?" after the fact.
enum FaultKind { sensor, command, delivery, connectivity }

extension FaultKindDisplay on FaultKind {
  String get label => switch (this) {
    FaultKind.sensor => 'Sensor',
    FaultKind.command => 'Command',
    FaultKind.delivery => 'Notification',
    FaultKind.connectivity => 'Connectivity',
  };

  String get description => switch (this) {
    FaultKind.sensor => 'A reading was missing, out of range, or stale',
    FaultKind.command => 'The controller refused an instruction from the app',
    FaultKind.delivery => 'An alert could not be delivered to somebody',
    FaultKind.connectivity => 'The controller could not reach the cloud',
  };

  IconData get icon => switch (this) {
    FaultKind.sensor => Icons.sensors_off,
    FaultKind.command => Icons.block,
    FaultKind.delivery => Icons.mark_email_unread_outlined,
    FaultKind.connectivity => Icons.cloud_off_outlined,
  };
}

/// How a fault ended.
enum FaultOutcome { recovered, degraded, unresolved }

extension FaultOutcomeDisplay on FaultOutcome {
  String get label => switch (this) {
    FaultOutcome.recovered => 'Recovered',
    FaultOutcome.degraded => 'Running degraded',
    FaultOutcome.unresolved => 'Unresolved',
  };

  StatusLevel get level => switch (this) {
    FaultOutcome.recovered => StatusLevel.normal,
    FaultOutcome.degraded => StatusLevel.warning,
    FaultOutcome.unresolved => StatusLevel.critical,
  };
}

/// One recorded failure.
///
/// The fields are the questions somebody actually asks about a fault: what
/// failed, when, what the system tried, and what it did instead. A log that
/// only says "sensor error" cannot answer any of them.
class FaultRecord {
  const FaultRecord({
    required this.id,
    required this.kind,
    required this.source,
    required this.summary,
    required this.detail,
    required this.timestamp,
    required this.outcome,
    this.attempts = 0,
    this.fallback,
    this.durationLabel,
  });

  final String id;
  final FaultKind kind;

  /// What produced the fault — a sensor name, a channel, a person.
  final String source;

  final String summary;

  /// The technical line: the raw reading, the reason a command was refused.
  final String detail;

  final String timestamp;
  final FaultOutcome outcome;

  /// How many times the system retried before giving up or succeeding.
  final int attempts;

  /// What the system did instead, when it could not do the intended thing.
  final String? fallback;

  /// How long the fault lasted, when that is known.
  final String? durationLabel;
}

/// One line of the automatic control's reasoning.
///
/// The decision engine already explains itself on screen; this keeps those
/// explanations after the fact, so a device's past behaviour can be accounted
/// for rather than guessed at.
class DecisionRecord {
  const DecisionRecord({
    required this.timestamp,
    required this.device,
    required this.rule,
    required this.outcome,
    required this.reason,
  });

  final String timestamp;
  final String device;

  /// Which rule in the priority ladder decided it.
  final String rule;

  /// What the device was set to, e.g. "On".
  final String outcome;

  final String reason;
}
