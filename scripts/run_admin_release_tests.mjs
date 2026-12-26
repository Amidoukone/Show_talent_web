#!/usr/bin/env node

import { spawnSync } from 'node:child_process';
import path from 'node:path';
import process from 'node:process';

const flutterRoot =
  process.env.FLUTTER_ROOT ?? process.env.FLUTTER_HOME ?? 'C:\\Flutter\\src\\flutter';
const dartExecutable = path.join(
  flutterRoot,
  'bin',
  'cache',
  'dart-sdk',
  'bin',
  process.platform === 'win32' ? 'dart.exe' : 'dart',
);
const flutterToolsSnapshot = path.join(
  flutterRoot,
  'bin',
  'cache',
  'flutter_tools.snapshot',
);
const flutterToolsPackageConfig = path.join(
  flutterRoot,
  'packages',
  'flutter_tools',
  '.dart_tool',
  'package_config.json',
);

const groups = [
  {
    name: 'Environment and release guardrails',
    tests: [
      'test/app_environment_test.dart',
      'test/admin_release_guardrails_test.dart',
      'test/admin_text_quality_guardrails_test.dart',
      'test/admin_responsive_guardrails_test.dart',
      'test/contact_intake_management_guardrails_test.dart',
      'test/private_contact_cache_test.dart',
      'test/admin_callable_catalog_test.dart',
    ],
  },
  {
    name: 'Contract status proof review',
    tests: ['test/contract_proof_review_test.dart'],
  },
  {
    name: 'Club video player consent',
    tests: ['test/video_player_consent_test.dart'],
  },
  {
    name: 'Club link exceptions',
    tests: ['test/club_link_exceptions_test.dart'],
  },
  {
    name: 'Messaging config and guardian consent',
    tests: [
      'test/messaging_config_test.dart',
      'test/guardian_consent_visibility_test.dart',
      'test/guardian_consent_evidence_upload_test.dart',
      'test/managed_player_declaration_review_test.dart',
    ],
  },
  {
    name: 'Contact leak reports',
    tests: ['test/contact_leak_reports_test.dart'],
  },
  {
    name: 'Club enrollment surfaces',
    tests: [
      'test/club_enrollment_visibility_test.dart',
      'test/club_agreement_upload_test.dart',
      'test/admin_document_panel_test.dart',
    ],
  },
  {
    name: 'Managed account services',
    tests: [
      'test/managed_account_service_test.dart',
      'test/managed_account_provision_result_test.dart',
    ],
  },
  {
    name: 'Managed account widget',
    tests: ['test/managed_accounts_widget_test.dart'],
  },
  {
    name: 'User management widget',
    tests: ['test/user_management_widget_test.dart'],
  },
  {
    name: 'Audit 2026-11-21 cross-repo coherence',
    tests: ['test/audit_2026_11_21_coherence_test.dart'],
  },
];

for (const group of groups) {
  process.stdout.write(`\n==> ${group.name}\n`);

  const result = spawnSync(
    dartExecutable,
    [
      `--packages=${flutterToolsPackageConfig}`,
      flutterToolsSnapshot,
      'test',
      ...group.tests,
    ],
    {
      stdio: 'inherit',
      shell: false,
    },
  );

  if (result.error) {
    process.stderr.write(`Unable to run Flutter tests: ${result.error.message}\n`);
    process.exitCode = 1;
    break;
  }

  if (result.status !== 0) {
    process.exitCode = result.status ?? 1;
    break;
  }
}
