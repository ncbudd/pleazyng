import 'package:flutter/foundation.dart';

// Only development builds may select the isolated store sandbox.
const billingSandbox = kDebugMode && bool.fromEnvironment('BILLING_SANDBOX');
const billingHost = billingSandbox ? 'pleazyng-billing-test.snape.tech' : 'billing.pleazyng.app';
const billingTestPass = billingSandbox ? String.fromEnvironment('BILLING_TEST_PASS') : '';
const billingAudience = billingSandbox ? 'pleazyng.sandbox.account.v1' : 'pleazyng.account.v1';
