import 'package:flutter/material.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

/// True when the user wants to spend their one free photo estimate now.
Future<bool> confirmFreeBodyFatEstimate(BuildContext context) async =>
    await wardConfirm(
      context,
      title: 'Your one free estimate',
      body: 'Free accounts get one AI body fat estimate. Your photo is sent to '
          'our AI and is not saved.',
      confirm: 'CHOOSE A PHOTO',
      cancel: 'NOT NOW',
    ) ??
    false;

/// Says the free estimate is spent. True when the user asks to see PRO.
Future<bool> showFreeBodyFatUsed(BuildContext context, String message) async =>
    await wardConfirm(
      context,
      title: 'Free estimate used',
      body: message,
      confirm: 'ABOUT PRO',
      cancel: 'CLOSE',
    ) ??
    false;
