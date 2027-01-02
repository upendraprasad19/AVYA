// scripts/delete_account_on_request.js: looking changes nothing, and only an
// exact account is deleted (docs/runbooks/delete-account-by-email.md).
@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/spawn.dart';

void main() {
  Object? ask(String expression) {
    final r = runSpawn('node', [
      '-e',
      "const s = require('./scripts/delete_account_on_request.js');"
          'let a; try { a = $expression } catch (e) { a = { thrown: e.message } }'
          'console.log(JSON.stringify(a))'
    ], why: 'the pure parts of delete_account_on_request.js');
    expect(r.exitCode, 0, reason: '${r.stderr}');
    return jsonDecode(r.stdout as String);
  }

  const id = '11111111-1111-4111-8111-111111111111';

  test('without --execute nothing is sent', () {
    expect(ask("s.decide([{id: '$id'}], [])"), {'stop': contains('Nothing was changed')});
    expect(ask("s.decide([{id: '$id'}], ['--anyway'])"), contains('stop'));
  });

  test('no account, or two: nothing is sent', () {
    expect(ask("s.decide([], ['--execute'])"), contains('stop'));
    expect(ask("s.decide([{id: 'a'}, {id: 'b'}], ['--execute'])"), contains('stop'));
  });

  test('what the server gets', () {
    final body = {'on_behalf_of': id, 'confirmation_token': 'DELETE-MY-ACCOUNT-11111111'};
    expect(ask("s.decide([{id: '$id'}], ['--execute'])"), {'body': body});
    expect(ask("s.decide([{id: '$id'}], ['--execute', '--anyway'])"), {
      'body': {...body, 'delete_anyway': true}
    });
  });

  test('an address that could end the query is refused', () {
    for (final bad in [r"a\'b@c.d", 'a@b;c', 'nobody', r'a@b\\']) {
      expect(ask("s.lookUp('$bad')"), contains('thrown'), reason: bad);
    }
    expect(ask("s.lookUp('a.b+c@d.co')"), contains("lower('a.b+c@d.co')"));
  });
}
