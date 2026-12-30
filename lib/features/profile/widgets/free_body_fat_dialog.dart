import 'package:flutter/material.dart';

/// True when the user wants to spend their one free photo estimate now.
Future<bool> confirmFreeBodyFatEstimate(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Your one free estimate'),
        content: const Text(
            'Free accounts get one AI body fat estimate. Your photo is sent to '
            'our AI and is not saved.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Not now'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Choose a photo'),
          ),
        ],
      ),
    ) ??
    false;
